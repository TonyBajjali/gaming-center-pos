const assert = require('node:assert/strict');
const { test } = require('node:test');
const { startSignedIn, addBasics } = require('./helpers');

async function setUp(t) {
  const ctx = await startSignedIn(t);
  Object.assign(ctx, await addBasics(ctx));
  const { worker, customer, station, product, time } = ctx;
  ctx.open = async () => (await worker('POST', '/orders/open', { customer_id: customer.id })).body.id;
  ctx.play = async (minutes = 20) => {
    const { id } = (await worker('POST', '/sessions/start', { customer_id: customer.id, platform_id: station.id })).body;
    time.advance(minutes);
    return (await worker('POST', `/sessions/${id}/stop`, {})).body;
  };
  ctx.addCola = (order, quantity = 1) =>
    worker('POST', `/orders/${order}/add-product`, { product_id: product.id, quantity });
  ctx.stock = async () => (await worker('GET', `/products/${product.id}`)).body.quantity;
  ctx.checkout = (order, body = {}) =>
    worker('POST', `/orders/${order}/checkout`, { payment_method: 'cash', amount_given: 100, ...body });
  ctx.orderOf = async (order) => (await worker('GET', `/orders/${order}`)).body;
  return ctx;
}

test('an order with a session and products, from opening to payment', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  const session = await ctx.play(20); // 1.00
  await ctx.worker('POST', `/orders/${order}/add-session`, { session_id: session.id });
  const added = await ctx.addCola(order, 2); // 3.00
  assert.equal(added.body.order.total_amount, 4);

  const paid = await ctx.checkout(order, { discount_amount: 0.5, amount_given: 5 });
  assert.equal(paid.status, 200);
  assert.equal(paid.body.order.status, 'paid');
  assert.deepEqual(paid.body.totals, { subtotal: 4, discount: 0.5, total: 3.5 });
  assert.equal(paid.body.cash_payment.amount, 3.5, 'the sale, not the cash handed over');
  assert.equal(paid.body.cash_payment.excess_amount, 1.5);

  const { items, customer } = await ctx.orderOf(order);
  assert.equal(customer.name, 'Robin Example');
  assert.equal(items[0].session.total_minutes, 20);
  assert.equal(items[0].platform_label, 'PC 01');
  assert.equal(items[1].product.name, 'Cola');
  const [listed] = (await ctx.worker('GET', '/orders?include=details')).body;
  assert.deepEqual(listed.items, items);
});

test('a customer has one open order at a time', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  const second = await ctx.worker('POST', '/orders/open', { customer_id: ctx.customer.id });
  assert.equal(second.status, 409);
  assert.equal(second.body.order_id, order);
});

test('a session is billed once, finished, and to its own customer', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  const session = await ctx.play();
  const add = (id, session_id) => ctx.worker('POST', `/orders/${id}/add-session`, { session_id });
  const other = (await ctx.worker('POST', '/customers', { name: 'Other', phone: '555-0190' })).body;
  const otherOrder = (await ctx.worker('POST', '/orders/open', { customer_id: other.id })).body.id;

  assert.equal((await add(otherOrder, session.id)).body.error, 'WRONG_CUSTOMER');
  assert.equal((await add(order, session.id)).status, 200);
  assert.equal((await add(order, session.id)).body.error, 'SESSION_ALREADY_ADDED');
  await ctx.checkout(order);
  const later = await ctx.open();
  assert.equal((await add(later, session.id)).body.error, 'SESSION_ALREADY_ADDED', 'not on a second order either');
  assert.equal((await ctx.admin('PUT', `/sessions/${session.id}`, { price_per_hour: 1 })).body.error, 'SESSION_IN_USE');
  assert.equal((await ctx.admin('DELETE', `/sessions/${session.id}`)).body.error, 'SESSION_IN_USE');

  const running = (await ctx.worker('POST', '/sessions/start',
    { customer_id: ctx.customer.id, platform_id: ctx.station.id })).body;
  assert.equal((await add(later, running.id)).body.error, 'INVALID_SESSION_STATE');
});

test('stock follows the order and is never oversold', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  const change = (delta) =>
    ctx.worker('POST', `/orders/${order}/update-product-qty`, { product_id: ctx.product.id, delta });
  await ctx.addCola(order, 4);
  assert.equal(await ctx.stock(), 6);
  const tooMany = await ctx.addCola(order, 7);
  assert.equal(tooMany.body.error, 'INSUFFICIENT_STOCK');
  assert.equal(tooMany.body.available, 6);
  assert.equal((await change(-1)).body.quantity, 3);
  assert.equal(await ctx.stock(), 7);
  assert.equal((await change(-4)).body.error, 'NO_ITEM');
  assert.equal((await change(-3)).body.order.total_amount, 0);
  assert.equal(await ctx.stock(), 10);
});

test('units sold after a price change keep their own price', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  await ctx.addCola(order, 2);
  await ctx.admin('PUT', `/products/${ctx.product.id}`, { price: 2 });
  await ctx.addCola(order, 1);
  assert.equal((await ctx.orderOf(order)).order.total_amount, 5);
});

test('cancelling puts products back and keeps the order in the history', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  await ctx.addCola(order, 4);
  assert.equal((await ctx.worker('PUT', `/orders/${order}`, { status: 'cancelled' })).body.status, 'cancelled');
  assert.equal(await ctx.stock(), 10);
  assert.equal((await ctx.orderOf(order)).items.length, 1);
  assert.equal((await ctx.addCola(order)).body.error, 'INVALID_STATE');
});

test('an order cannot be marked as paid by hand', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  await ctx.addCola(order);
  for (const body of [{ status: 'paid' }, { status: 'completed' }, { total_amount: 0 }, {}]) {
    assert.equal((await ctx.worker('PUT', `/orders/${order}`, body)).status, 400);
  }
  assert.equal((await ctx.orderOf(order)).order.status, 'open');
});

test('discounts keep their cents and cannot exceed the subtotal', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  await ctx.addCola(order, 2);
  const discount = (value) => ctx.worker('PUT', `/orders/${order}`, { discount: value });
  assert.equal((await discount(0.75)).body.total_amount, 2.25);
  assert.equal((await discount(3.01)).body.error, 'DISCOUNT_TOO_LARGE');
  assert.equal((await discount(-1)).status, 400);
  assert.equal((await ctx.orderOf(order)).order.discount, 0.75);
  assert.equal((await discount(3)).body.total_amount, 0);
});

test('a refused checkout changes nothing', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  assert.equal((await ctx.checkout(order)).body.error, 'EMPTY_ORDER');
  await ctx.addCola(order, 2);
  const before = await ctx.orderOf(order);

  assert.equal((await ctx.checkout(order, { amount_given: 2, discount_amount: 0.5 })).body.error, 'INSUFFICIENT_PAYMENT');
  assert.equal((await ctx.checkout(order, { payment_method: 'favour' })).status, 400);
  assert.equal((await ctx.checkout(order, { discount_amount: 50 })).body.error, 'DISCOUNT_TOO_LARGE');
  const after = await ctx.orderOf(order);
  assert.equal(after.order.status, 'open');
  assert.equal(after.order.discount, before.order.discount);
  assert.equal(ctx.db.prepare('SELECT COUNT(*) AS n FROM receipts').get().n, 0);
});

test('a failure in the middle of a checkout rolls everything back', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  await ctx.addCola(order, 2);
  ctx.db.exec(`CREATE TRIGGER fail BEFORE INSERT ON cash_payments BEGIN SELECT RAISE(ABORT, 'disk trouble'); END`);
  const res = await ctx.checkout(order, { discount_amount: 1 });
  assert.ok(res.status >= 400);
  assert.ok(!JSON.stringify(res.body).includes('disk trouble'));
  const count = (table) => ctx.db.prepare(`SELECT COUNT(*) AS n FROM ${table}`).get().n;
  assert.deepEqual([count('receipts'), count('cash_payments')], [0, 0]);
  const { order: row } = await ctx.orderOf(order);
  assert.deepEqual([row.status, row.discount], ['open', 0]);

  ctx.db.exec('DROP TRIGGER fail');
  assert.equal((await ctx.checkout(order)).status, 200);
});

test('a customer who is still playing cannot check out', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  await ctx.addCola(order);
  await ctx.worker('POST', '/sessions/start', { customer_id: ctx.customer.id, platform_id: ctx.station.id });
  assert.equal((await ctx.checkout(order)).body.error, 'CUSTOMER_IN_SESSION');
  assert.equal((await ctx.worker('PUT', `/orders/${order}`, { status: 'cancelled' })).body.error, 'CUSTOMER_IN_SESSION');
});

test('paying twice is not possible', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  await ctx.addCola(order);
  const results = await Promise.all([ctx.checkout(order), ctx.checkout(order)]);
  assert.deepEqual(results.map((r) => r.status).sort(), [200, 409]);
  assert.equal(ctx.db.prepare('SELECT COUNT(*) AS n FROM cash_payments').get().n, 1);
});

test('a payment can be undone for 20 minutes, with the discount kept', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  await ctx.addCola(order, 2);
  await ctx.checkout(order, { discount_amount: 1 });
  ctx.time.advance(20);
  const undone = await ctx.worker('POST', `/orders/${order}/undo-checkout`);
  assert.deepEqual([undone.body.order.status, undone.body.order.total_amount], ['open', 2]);
  assert.equal((await ctx.admin('GET', '/cash/drawer')).body.balance, 0);
  assert.equal(ctx.db.prepare('SELECT COUNT(*) AS n FROM receipts WHERE voided_at IS NOT NULL').get().n, 1);

  await ctx.checkout(order);
  ctx.time.advance(21);
  assert.equal((await ctx.worker('POST', `/orders/${order}/undo-checkout`)).body.error, 'UNDO_EXPIRED');
});

test('marking a payment as completed does not shorten the time to undo it', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  assert.equal((await ctx.worker('POST', `/orders/${order}/complete`)).body.error, 'INVALID_STATE');
  await ctx.addCola(order);
  await ctx.checkout(order);
  ctx.time.advance(10);
  assert.equal((await ctx.worker('POST', `/orders/${order}/complete`)).body.status, 'completed');
  ctx.time.advance(10);
  assert.equal((await ctx.worker('POST', `/orders/${order}/undo-checkout`)).body.order.status, 'open');

  await ctx.checkout(order);
  ctx.time.advance(20);
  await ctx.worker('POST', `/orders/${order}/complete`);
  ctx.time.advance(1);
  assert.equal((await ctx.worker('POST', `/orders/${order}/undo-checkout`)).body.error, 'UNDO_EXPIRED');
});

test('only administrators delete orders, and never paid ones', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  await ctx.addCola(order, 3);
  assert.equal((await ctx.worker('DELETE', `/orders/${order}`)).status, 403);
  assert.equal((await ctx.admin('DELETE', `/orders/${order}`)).status, 204);
  assert.equal(await ctx.stock(), 10);
  const paid = await ctx.open();
  await ctx.addCola(paid);
  await ctx.checkout(paid);
  assert.equal((await ctx.admin('DELETE', `/orders/${paid}`)).body.error, 'ORDER_HAS_PAYMENTS');
});

test('a session taken off the bill stays in the history', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.open();
  const session = await ctx.play();
  await ctx.worker('POST', `/orders/${order}/add-session`, { session_id: session.id });
  const removed = await ctx.worker('DELETE', `/orders/${order}/sessions/${session.id}`);
  assert.equal(removed.body.total_amount, 0);
  assert.equal((await ctx.worker('GET', `/sessions/${session.id}`)).body.status, 'finished');
  assert.ok(ctx.db.prepare("SELECT 1 FROM audit_log WHERE action = 'waive-session'").get());
});

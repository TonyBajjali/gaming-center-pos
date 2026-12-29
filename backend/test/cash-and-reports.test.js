const assert = require('node:assert/strict');
const { test } = require('node:test');
const { startSignedIn, addBasics } = require('./helpers');

async function setUp(t) {
  const ctx = await startSignedIn(t);
  Object.assign(ctx, await addBasics(ctx));
  ctx.sell = async (quantity, payment = { payment_method: 'cash', amount_given: 50 }) => {
    const { id } = (await ctx.admin('POST', '/orders/open', { customer_id: ctx.customer.id })).body;
    await ctx.admin('POST', `/orders/${id}/add-product`, { product_id: ctx.product.id, quantity });
    assert.equal((await ctx.admin('POST', `/orders/${id}/checkout`, payment)).status, 200);
    return id;
  };
  ctx.drawer = async () => (await ctx.admin('GET', '/cash/drawer')).body;
  return ctx;
}

test('the drawer holds opening cash, sales and movements, without card sales', async (t) => {
  const ctx = await setUp(t);
  await ctx.admin('POST', '/cash/drawer-in', { amount: 20, note: 'Change' });
  await ctx.sell(2);
  await ctx.sell(1, { payment_method: 'card' });
  await ctx.admin('POST', '/cash/drawer-out', { amount: 5.5 });
  assert.equal((await ctx.drawer()).balance, 17.5);
  assert.equal((await ctx.admin('POST', '/cash/drawer-out', { amount: 100 })).body.error, 'NOT_ENOUGH_CASH');
  assert.equal((await ctx.admin('POST', '/cash/drawer-in', { amount: 0 })).status, 400);
});

test('closing a shift records the difference and starts the next one', async (t) => {
  const ctx = await setUp(t);
  const order = await ctx.sell(4);
  const closed = (await ctx.admin('POST', '/cash/close-shift', { counted_amount: 5 })).body;
  assert.equal(closed.drawerBalance, 6);
  assert.equal(closed.difference, -1);
  assert.equal(closed.shift.closed_by, 'Test Admin');
  const next = await ctx.drawer();
  assert.deepEqual([next.opening_balance, next.cashSales, next.balance], [5, 0, 5]);
  assert.equal((await ctx.admin('POST', `/orders/${order}/undo-checkout`)).body.error, 'SHIFT_CLOSED');
  const second = (await ctx.admin('POST', '/cash/close-shift', {})).body;
  assert.equal(second.totalCashPayments, 0, 'earlier sales are not counted again');
});

test('reports count a payment on its local day and leave out undone ones', async (t) => {
  const ctx = await setUp(t);
  ctx.time.now = new Date(2026, 2, 10, 12, 5);
  await ctx.sell(2);
  const undone = await ctx.sell(1);
  await ctx.admin('POST', `/orders/${undone}/undo-checkout`);
  await ctx.admin('PUT', `/orders/${undone}`, { status: 'cancelled' });
  const report = async (path) => (await ctx.admin('GET', path)).body;

  const daily = await report('/cash/report/daily?date=2026-03-10');
  assert.deepEqual([daily.totalCash, daily.count], [3, 1]);
  assert.equal((await report('/cash/report/daily?date=2026-03-09')).count, 0);
  assert.equal((await report('/cash/report/monthly?year=2026&month=3')).totalCash, 3);
  assert.equal((await report('/cash/report/range?from=2026-03-01&to=2026-03-10')).totalCash, 3);
  assert.equal((await ctx.admin('GET', '/cash/report/monthly?year=2026&month=13')).status, 400);
});

test('the late evening belongs to the same business day', async (t) => {
  const ctx = await startSignedIn(t);
  Object.assign(ctx, await addBasics(ctx));
  for (const [hour, minute] of [[23, 59], [24, 1]]) {
    ctx.time.now = new Date(2026, 2, 10, hour, minute);
    const body = { username: 'boss', password: 'correct horse 1' };
    const { token } = (await ctx.request('POST', '/auth/login', { body })).body;
    const post = (path, data) => ctx.request('POST', path, { token, body: data });
    const { id } = (await post('/orders/open', { customer_id: ctx.customer.id })).body;
    await post(`/orders/${id}/add-product`, { product_id: ctx.product.id });
    await post(`/orders/${id}/checkout`, { amount_given: 5 });
    ctx.token = token;
  }
  for (const day of ['2026-03-10', '2026-03-11']) {
    const res = await ctx.request('GET', `/cash/report/daily?date=${day}`, { token: ctx.token });
    assert.equal(res.body.count, 1, day);
  }
});

test('the summary adds up', async (t) => {
  const ctx = await setUp(t);
  await ctx.sell(2, { payment_method: 'cash', amount_given: 10, discount_amount: 0.5 });
  await ctx.sell(3, { payment_method: 'card' });
  const started = (await ctx.admin('POST', '/sessions/start',
    { customer_id: ctx.customer.id, platform_id: ctx.station.id })).body;
  ctx.time.advance(20);
  await ctx.admin('POST', `/sessions/${started.id}/stop`, {});
  const { id } = (await ctx.admin('POST', '/orders/open', { customer_id: ctx.customer.id })).body;
  await ctx.admin('POST', `/orders/${id}/add-session`, { session_id: started.id });
  await ctx.admin('POST', `/orders/${id}/checkout`, { payment_method: 'card' });

  const s = (await ctx.admin('GET', '/reports/summary?from=2026-03-10&to=2026-03-10')).body;
  assert.deepEqual([s.orders, s.gross_sales, s.discounts, s.net_sales], [3, 8.5, 0.5, 8]);
  const sum = (rows, key) => rows.reduce((total, row) => total + row[key], 0);
  assert.equal(sum(s.by_day, 'net'), s.net_sales);
  assert.equal(sum(s.by_payment_method, 'net'), s.net_sales);
  assert.equal(sum(s.by_station_type, 'gross') + sum(s.top_products, 'gross'), s.gross_sales);
  assert.deepEqual(s.by_station_type[0], { station_type: 'PC', sessions: 1, minutes: 20, gross: 1 });
});

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { startSignedIn, addBasics } = require('./helpers');

test('customers: phone rules, uniqueness, search and deletion', async (t) => {
  const { admin, worker } = await startSignedIn(t);
  const add = (name, phone) => worker('POST', '/customers', { name, phone });
  const first = await add('Sam Sample', '555-0110');
  assert.equal(first.status, 201);
  assert.equal((await add('Copy', '(555) 0110')).body.error, 'PHONE_ALREADY_EXISTS', 'same digits');
  assert.equal((await add('Bad', '12345')).status, 400);
  assert.equal((await add('   ', '555-0111')).status, 400);
  assert.equal((await worker('GET', '/customers?search=sam')).body.length, 1);

  const url = `/customers/${first.body.id}`;
  assert.equal((await admin('POST', `${url}/archive`)).body.success, true);
  assert.equal((await worker('GET', '/customers')).body.length, 0);
  assert.equal((await admin('GET', '/customers/deleted')).body.length, 1);
  assert.equal((await add('New owner', '555-0110')).status, 201, 'the number is free again');
  assert.equal((await admin('DELETE', url)).status, 204);
});

test('customers with an open order or a history stay', async (t) => {
  const ctx = await startSignedIn(t);
  const { customer } = await addBasics(ctx);
  await ctx.worker('POST', '/orders/open', { customer_id: customer.id });
  assert.equal((await ctx.admin('POST', `/customers/${customer.id}/archive`)).body.error, 'CUSTOMER_HAS_OPEN_ORDER');
  assert.equal((await ctx.admin('DELETE', `/customers/${customer.id}`)).body.error, 'CUSTOMER_HAS_HISTORY');
});

test('stations: unique labels, prices per type', async (t) => {
  const { admin } = await startSignedIn(t);
  const add = (device_label, name = 'PC') => admin('POST', '/platforms', { name, device_label, hourly_price: 3 });
  const one = (await add('PC 01')).body;
  assert.equal(one.capacity, 1);
  assert.equal((await add('Console A1', 'Console A')).body.capacity, 4);
  assert.equal((await add('pc 01')).body.error, 'DUPLICATE_DEVICE_LABEL');
  await add('PC 02');
  const updated = (await admin('PATCH', '/platforms/by-name/pc/price', { hourly_price: 3.5 })).body;
  assert.equal(updated.updatedCount, 2);
  assert.equal((await admin('GET', `/platforms/${one.id}`)).body.hourly_price, 3.5);
  assert.equal((await admin('PATCH', '/platforms/by-name/none/price', { hourly_price: 3 })).status, 404);
  assert.equal((await admin('PUT', `/platforms/${one.id}`, { hourly_price: 0 })).status, 400);
  await admin('PUT', `/platforms/${one.id}`, { active: false });
  assert.equal((await add('PC 01')).status, 201, 'a retired label can be used again');
});

test('products: validation and protection of sold products', async (t) => {
  const ctx = await startSignedIn(t);
  const { product, customer } = await addBasics(ctx);
  const add = (body) => ctx.admin('POST', '/products', { name: 'Chips', price: 1, ...body });
  assert.equal((await add({ price: -1 })).status, 400);
  assert.equal((await add({ category: 'weapon' })).status, 400);
  assert.equal((await add({ quantity: 1.5 })).status, 400);
  assert.equal((await add({ name: 'COLA' })).body.error, 'DUPLICATE_PRODUCT');
  const order = (await ctx.worker('POST', '/orders/open', { customer_id: customer.id })).body.id;
  await ctx.worker('POST', `/orders/${order}/add-product`, { product_id: product.id });
  assert.equal((await ctx.admin('PUT', `/products/${product.id}`, { active: false })).body.error, 'PRODUCT_IN_USE');
  assert.equal((await ctx.admin('DELETE', `/products/${product.id}`)).body.error, 'PRODUCT_IN_USE');
});

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { startSignedIn, addBasics } = require('./helpers');

async function setUp(t) {
  const ctx = await startSignedIn(t);
  return { ...ctx, ...(await addBasics(ctx)) };
}
const startBody = ({ customer, station }) => ({ customer_id: customer.id, platform_id: station.id });

test('a session is timed and priced by the server', async (t) => {
  const ctx = await setUp(t);
  const started = await ctx.worker('POST', '/sessions/start', startBody(ctx));
  assert.equal(started.status, 201);
  assert.equal(started.body.status, 'running');
  assert.equal((await ctx.worker('GET', `/platforms/${ctx.station.id}`)).body.in_session, true);

  // Within the 30 idle minutes, so that the worker stays signed in.
  for (let i = 0; i < 3; i += 1) { ctx.time.advance(29); await ctx.worker('GET', '/auth/me'); }
  ctx.time.advance(3);
  const stopped = (await ctx.worker('POST', `/sessions/${started.body.id}/stop`, { total_price: 0 })).body;
  assert.equal(stopped.total_minutes, 90);
  assert.equal(stopped.total_price, 5); // 4.50, rounded up
  assert.equal((await ctx.worker('GET', `/platforms/${ctx.station.id}`)).body.in_session, false);
  assert.equal((await ctx.worker('POST', `/sessions/${started.body.id}/stop`, {})).status, 409);
});

test('a price change does not affect a running session', async (t) => {
  const ctx = await setUp(t);
  const { id } = (await ctx.worker('POST', '/sessions/start', startBody(ctx))).body;
  await ctx.admin('PATCH', `/platforms/${ctx.station.id}/price`, { hourly_price: 30 });
  ctx.time.advance(20);
  const stopped = (await ctx.worker('POST', `/sessions/${id}/stop`, {})).body;
  assert.equal(stopped.price_per_hour, 3);
  assert.equal(stopped.total_price, 1);
});

test('stations have a capacity', async (t) => {
  const ctx = await setUp(t);
  const people = [];
  for (let i = 0; i < 5; i += 1) {
    people.push((await ctx.worker('POST', '/customers', { name: `Player ${i}`, phone: `555-018${i}` })).body);
  }
  const start = (person, station) =>
    ctx.worker('POST', '/sessions/start', { customer_id: person.id, platform_id: station.id });
  assert.equal((await start(people[0], ctx.station)).status, 201);
  assert.equal((await start(people[1], ctx.station)).body.error, 'PLATFORM_BUSY');

  const console1 = (await ctx.admin('POST', '/platforms', { name: 'Console A', device_label: 'Console A1', hourly_price: 4 })).body;
  for (const person of people.slice(0, 4)) assert.equal((await start(person, console1)).status, 201);
  assert.equal((await start(people[4], console1)).body.error, 'PLATFORM_BUSY');
  assert.equal((await start(people[0], console1)).body.error, 'ALREADY_PLAYING');
});

test('start and end times must make sense', async (t) => {
  const ctx = await setUp(t);
  const at = (minutes) => new Date(ctx.time.now.getTime() + minutes * 60_000).toISOString();
  const start = (start_time) => ctx.worker('POST', '/sessions/start', { ...startBody(ctx), start_time });
  assert.equal((await start(at(10))).status, 400, 'future');
  assert.equal((await start(at(-25 * 60))).status, 400, 'more than a day ago');
  assert.equal((await start('yesterday')).status, 400, 'not a date');
  const { id } = (await start(at(-60))).body;
  const stop = (end_time) => ctx.worker('POST', `/sessions/${id}/stop`, { end_time });
  assert.equal((await stop(at(-61))).status, 400, 'before the start');
  assert.equal((await stop(at(10))).status, 400, 'future');
  assert.equal((await stop(at(-30))).body.total_minutes, 30);
});

test('a session needs an existing customer and an active station', async (t) => {
  const ctx = await setUp(t);
  const start = () => ctx.worker('POST', '/sessions/start', startBody(ctx));
  assert.equal((await ctx.worker('POST', '/sessions/start', { ...startBody(ctx), customer_id: 999 })).status, 404);
  await ctx.admin('PUT', `/platforms/${ctx.station.id}`, { active: false });
  assert.equal((await start()).status, 404);
  await ctx.admin('PUT', `/platforms/${ctx.station.id}`, { active: true });
  await ctx.admin('POST', `/customers/${ctx.customer.id}/archive`);
  assert.equal((await start()).status, 404);
});

test('a correction is for administrators and is priced again by the server', async (t) => {
  const ctx = await setUp(t);
  const { id } = (await ctx.worker('POST', '/sessions/start', startBody(ctx))).body;
  assert.equal((await ctx.admin('PUT', `/sessions/${id}`, { price_per_hour: 6 })).status, 409, 'still running');
  ctx.time.advance(20);
  await ctx.worker('POST', `/sessions/${id}/stop`, {});
  assert.equal((await ctx.worker('PUT', `/sessions/${id}`, { price_per_hour: 1 })).status, 403);
  const fixed = (await ctx.admin('PUT', `/sessions/${id}`, { price_per_hour: 6, total_price: 0, total_minutes: 1 })).body;
  assert.deepEqual([fixed.total_minutes, fixed.total_price], [20, 2]);
  assert.ok(ctx.db.prepare("SELECT 1 FROM audit_log WHERE action = 'correct' AND entity_id = ?").get(id));
});

test('the session list filters by day, customer and station', async (t) => {
  const ctx = await setUp(t);
  const { id } = (await ctx.worker('POST', '/sessions/start', startBody(ctx))).body;
  const count = async (query) => (await ctx.worker('GET', `/sessions?${query}`)).body.length;
  assert.equal(await count('date=2026-03-10'), 1);
  assert.equal(await count('date=2026-03-11'), 0);
  assert.equal(await count('status=running&customer_name=robin&platform_label=PC'), 1);
  assert.equal(await count('customer_id=999'), 0);
  assert.deepEqual((await ctx.worker('GET', '/sessions/active')).body.map((s) => s.id), [id]);
});

test('busy stations and playing customers cannot be removed', async (t) => {
  const ctx = await setUp(t);
  await ctx.worker('POST', '/sessions/start', startBody(ctx));
  assert.equal((await ctx.admin('PUT', `/platforms/${ctx.station.id}`, { active: false })).body.error, 'PLATFORM_BUSY');
  assert.equal((await ctx.admin('DELETE', `/platforms/${ctx.station.id}`)).status, 409);
  assert.equal((await ctx.admin('POST', `/customers/${ctx.customer.id}/archive`)).body.error, 'CUSTOMER_IN_SESSION');
});

test('a session can open the bill at the start and go on it at the end', async (t) => {
  const ctx = await setUp(t);
  const { id } = (await ctx.worker('POST', '/sessions/start', { ...startBody(ctx), open_order: true })).body;
  const [open] = (await ctx.worker('GET', '/orders?status=open&include=details')).body;
  assert.equal(open.order.customer_id, ctx.customer.id);
  assert.deepEqual(open.items, []);

  ctx.time.advance(20);
  const stopped = await ctx.worker('POST', `/sessions/${id}/stop`, { add_to_order: true });
  assert.equal(stopped.status, 200);
  const [billed, ...others] = (await ctx.worker('GET', '/orders?status=open&include=details')).body;
  assert.equal(others.length, 0, 'the open order is reused');
  assert.equal(billed.order.id, open.order.id);
  assert.equal(billed.items[0].session.id, id);
  assert.equal(billed.order.total_amount, stopped.body.total_price);
});

test('a session that cannot be billed keeps running', async (t) => {
  const ctx = await setUp(t);
  const { id } = (await ctx.worker('POST', '/sessions/start', startBody(ctx))).body;
  ctx.time.advance(20);
  ctx.db.exec("CREATE TEMP TRIGGER broken BEFORE INSERT ON main.order_items BEGIN SELECT RAISE(ABORT, 'disk trouble'); END");
  assert.ok((await ctx.worker('POST', `/sessions/${id}/stop`, { add_to_order: true })).status >= 400);
  assert.equal((await ctx.worker('GET', `/sessions/${id}`)).body.status, 'running');
  assert.deepEqual((await ctx.worker('GET', '/orders')).body, [], 'the order opened on the way is rolled back too');

  ctx.db.exec('DROP TRIGGER broken');
  assert.equal((await ctx.worker('POST', `/sessions/${id}/stop`, { add_to_order: true })).status, 200);
});

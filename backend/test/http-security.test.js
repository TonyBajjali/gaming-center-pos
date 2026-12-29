const assert = require('node:assert/strict');
const { test } = require('node:test');
const { startApp, startSignedIn } = require('./helpers');

test('web pages from other origins are refused, before anything runs', async (t) => {
  const { request, db } = await startApp(t);
  for (const origin of ['https://evil.example', 'null', 'http://localhost:3000']) {
    const res = await request('POST', '/auth/login', { headers: { origin }, body: {} });
    assert.equal(res.status, 403, origin);
    assert.equal(res.headers.get('access-control-allow-origin'), null);
  }
  assert.equal(db.prepare('SELECT COUNT(*) AS n FROM audit_log').get().n, 0);
});

test('a configured origin is allowed by its exact name', async (t) => {
  const { request } = await startApp(t, { allowedOrigins: ['http://localhost:5173'] });
  const ok = await request('GET', '/health', { headers: { origin: 'http://localhost:5173' } });
  assert.equal(ok.status, 200);
  assert.equal(ok.headers.get('access-control-allow-origin'), 'http://localhost:5173');
  assert.equal((await request('GET', '/health', { headers: { origin: 'http://localhost:51730' } })).status, 403);
});

test('a foreign Host header is refused (DNS rebinding)', async (t) => {
  const { rawRequest } = await startApp(t);
  assert.equal(await rawRequest('/health', { Host: 'rebind.example' }), 403);
  assert.equal(await rawRequest('/health', { Host: 'localhost:4310' }), 200);
});

test('bodies must be JSON, valid and small', async (t) => {
  const { request } = await startApp(t);
  const send = (body, type = 'application/json') =>
    request('POST', '/auth/login', { body, headers: { 'Content-Type': type } });
  assert.equal((await send('{"username":"a"}', 'text/plain')).status, 415);
  assert.equal((await send('username=a', 'application/x-www-form-urlencoded')).status, 415);
  assert.equal((await send('{oops')).body.error, 'INVALID_JSON');
  assert.equal((await send(JSON.stringify({ username: 'x'.repeat(100_000) }))).status, 413);
  assert.equal((await send('[]')).status, 400);
});

test('unexpected errors reveal nothing, but are logged with an id', async (t) => {
  const { request, services, logged } = await startSignedIn(t);
  services.auth.needsSetup = () => { throw new Error('secret detail in C:/internal/path'); };
  const res = await request('GET', '/auth/setup-status');
  assert.equal(res.status, 500);
  assert.deepEqual(Object.keys(res.body).sort(), ['error', 'message', 'request_id']);
  assert.ok(!JSON.stringify(res.body).includes('secret detail'));
  assert.ok(logged[0][0].includes(res.body.request_id));
  assert.match(logged[0][1].message, /secret detail/);
});

test('security headers are set and the framework is not announced', async (t) => {
  const { request } = await startApp(t);
  const { headers } = await request('GET', '/health');
  assert.equal(headers.get('x-powered-by'), null);
  assert.equal(headers.get('x-content-type-options'), 'nosniff');
  assert.equal(headers.get('cache-control'), 'no-store');
  assert.match(headers.get('content-security-policy'), /default-src 'none'/);
});

test('the general request limit works', async (t) => {
  const { request } = await startApp(t, { requestsPerMinute: 3 });
  const codes = [];
  for (let i = 0; i < 4; i += 1) codes.push((await request('GET', '/health')).status);
  assert.deepEqual(codes, [200, 200, 200, 429]);
});

test('text that looks like SQL is only text', async (t) => {
  const { admin, db } = await startSignedIn(t);
  const name = "Robert'); DROP TABLE customers;--";
  await admin('POST', '/customers', { name, phone: '555-0101' });
  const found = await admin('GET', `/customers?search=${encodeURIComponent("'); DROP")}`);
  assert.equal(found.body[0].name, name);
  assert.equal((await admin('GET', "/customers?search=%25' OR '1'='1")).body.length, 0);
  assert.equal((await admin('GET', '/customers?search=%25')).body.length, 0, '% is not a wildcard');
  assert.equal(db.prepare('SELECT COUNT(*) AS n FROM customers').get().n, 1);
});

test('wrong ids and unknown routes are answered cleanly', async (t) => {
  const { admin } = await startSignedIn(t);
  for (const id of ['0', '-1', '1.5', 'abc', '1e3', '99999999999999999999']) {
    assert.equal((await admin('GET', `/customers/${id}`)).status, 400, id);
  }
  assert.equal((await admin('GET', '/customers/999')).status, 404);
  assert.equal((await admin('GET', '/nope')).status, 404);
  assert.equal((await admin('GET', '/platforms/%zz')).status, 400);
});

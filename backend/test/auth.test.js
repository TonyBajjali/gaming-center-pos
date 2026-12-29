const assert = require('node:assert/strict');
const { test } = require('node:test');
const { startApp, startSignedIn, SETUP_CODE, ADMIN, WORKER } = require('./helpers');

test('first run: the administrator is created once, with the setup code', async (t) => {
  const { request, db } = await startApp(t);
  assert.deepEqual((await request('GET', '/auth/setup-status')).body, { needs_setup: true });
  assert.equal(db.prepare('SELECT COUNT(*) AS n FROM users').get().n, 0, 'no built-in account exists');

  const wrong = await request('POST', '/auth/setup', { body: { ...ADMIN, setup_code: 'wrong' } });
  assert.equal(wrong.status, 403);
  const weak = await request('POST', '/auth/setup', { body: { ...ADMIN, password: 'short', setup_code: SETUP_CODE } });
  assert.equal(weak.body.error, 'WEAK_PASSWORD');

  const ok = await request('POST', '/auth/setup', { body: { ...ADMIN, setup_code: SETUP_CODE } });
  assert.equal(ok.status, 201);
  assert.equal(ok.body.user.role, 'admin');
  const again = await request('POST', '/auth/setup', { body: { ...ADMIN, username: 'second', setup_code: SETUP_CODE } });
  assert.equal(again.body.error, 'ALREADY_SET_UP');
  assert.deepEqual((await request('GET', '/auth/setup-status')).body, { needs_setup: false });
});

test('two setup requests at the same moment create one administrator', async (t) => {
  const { request, db } = await startApp(t);
  const results = await Promise.all(['one', 'two'].map((username) =>
    request('POST', '/auth/setup', { body: { ...ADMIN, username, setup_code: SETUP_CODE } })));
  assert.deepEqual(results.map((r) => r.status).sort(), [201, 409]);
  assert.equal(db.prepare('SELECT COUNT(*) AS n FROM users').get().n, 1);
});

test('neither passwords nor usable tokens are stored', async (t) => {
  const { db, adminToken } = await startSignedIn(t);
  const dump = JSON.stringify([
    db.prepare('SELECT * FROM users').all(),
    db.prepare('SELECT * FROM auth_sessions').all(),
    db.prepare('SELECT * FROM audit_log').all(),
  ]);
  for (const secret of [ADMIN.password, WORKER.password, adminToken]) assert.ok(!dump.includes(secret));
  assert.match(db.prepare('SELECT password_hash FROM users').get().password_hash, /^\$2[aby]\$/);
});

test('login gives the same answer for every kind of failure', async (t) => {
  const { request, admin, workerUser } = await startSignedIn(t);
  await admin('PUT', `/users/${workerUser.id}`, { active: false });
  const attempts = [
    { username: ADMIN.username, password: 'wrong password' },
    { username: 'nobody', password: 'wrong password' },
    { username: WORKER.username, password: WORKER.password }, // correct, but deactivated
  ];
  for (const body of attempts) {
    const res = await request('POST', '/auth/login', { body });
    assert.equal(res.status, 401);
    assert.equal(res.body.error, 'INVALID_CREDENTIALS');
  }
});

test('identity headers are not a login', async (t) => {
  const { request } = await startSignedIn(t);
  for (const header of ['x-user-id', 'x-user', 'x-remote-user', 'x-forwarded-user']) {
    assert.equal((await request('GET', '/users', { headers: { [header]: '1' } })).status, 401, header);
  }
});

test('made-up and malformed tokens are rejected', async (t) => {
  const { request, adminToken } = await startSignedIn(t);
  for (const authorization of ['Bearer', 'Bearer x', `Bearer ${'A'.repeat(43)}`, `Basic ${adminToken}`, adminToken]) {
    assert.equal((await request('GET', '/auth/me', { headers: { authorization } })).status, 401, authorization);
  }
});

test('a session ends after 30 minutes without activity', async (t) => {
  const { admin, time } = await startSignedIn(t);
  time.advance(29);
  assert.equal((await admin('GET', '/auth/me')).status, 200);
  time.advance(29);
  assert.equal((await admin('GET', '/auth/me')).status, 200, 'activity keeps it alive');
  time.advance(30);
  assert.equal((await admin('GET', '/auth/me')).status, 401);
});

test('a session ends after 12 hours even with constant activity', async (t) => {
  const { admin, time } = await startSignedIn(t);
  for (let minutes = 0; minutes < 12 * 60 - 20; minutes += 20) {
    time.advance(20);
    assert.equal((await admin('GET', '/auth/me')).status, 200);
  }
  time.advance(20);
  assert.equal((await admin('GET', '/auth/me')).status, 401);
});

test('logout ends the session on the server', async (t) => {
  const { admin, worker } = await startSignedIn(t);
  assert.equal((await admin('POST', '/auth/logout')).status, 204);
  assert.equal((await admin('GET', '/auth/me')).status, 401);
  assert.equal((await worker('GET', '/auth/me')).status, 200, 'other sessions continue');
});

test('changing the password needs the current one and ends the other sessions', async (t) => {
  const { request, worker, time } = await startSignedIn(t);
  time.advance(1);
  const other = (await request('POST', '/auth/login', { body: WORKER })).body.token;
  const next = 'a brand new phrase';
  assert.equal((await worker('POST', '/auth/change-password', { current_password: 'no', new_password: next })).status, 403);
  assert.equal(
    (await worker('POST', '/auth/change-password', { current_password: WORKER.password, new_password: next })).status, 204);
  assert.equal((await worker('GET', '/auth/me')).status, 200);
  assert.equal((await request('GET', '/auth/me', { token: other })).status, 401);
  assert.equal((await request('POST', '/auth/login', { body: WORKER })).status, 401);
  assert.equal((await request('POST', '/auth/login', { body: { ...WORKER, password: next } })).status, 200);
});

test('five wrong passwords lock the account for a while, also on localhost', async (t) => {
  const { request } = await startSignedIn(t);
  const attempt = (password) => request('POST', '/auth/login', { body: { username: WORKER.username, password } });
  for (let i = 0; i < 5; i += 1) assert.equal((await attempt('wrong password')).status, 401);
  const blocked = await attempt(WORKER.password);
  assert.equal(blocked.status, 429);
  assert.equal(blocked.body.error, 'TOO_MANY_REQUESTS');
  assert.ok(blocked.headers.get('retry-after'));
  const spelling = await request('POST', '/auth/login', { body: { ...WORKER, username: ' CLERK ' } });
  assert.equal(spelling.status, 429, 'another spelling is the same account');
  assert.equal((await request('POST', '/auth/login', { body: ADMIN })).status, 200, 'other accounts still work');
});

test('guessing over many usernames is limited too', async (t) => {
  const { request } = await startApp(t, { loginMaxFailures: 1 });
  const codes = [];
  for (let i = 0; i < 8; i += 1) {
    codes.push((await request('POST', '/auth/login', { body: { username: `u${i}`, password: 'guess' } })).status);
  }
  assert.deepEqual(codes, [401, 401, 401, 401, 401, 401, 429, 429]);
});

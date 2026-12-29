const assert = require('node:assert/strict');
const { test } = require('node:test');
const { routeTable } = require('../src/routes');
const { PERMISSIONS, ADMIN_ONLY } = require('../src/middleware/auth');
const { startSignedIn, ADMIN, WORKER } = require('./helpers');

const concrete = (path) => path.replace(':name', 'PC').replace(/:\w+/g, '999');

test('every protected route refuses a request without a session', async (t) => {
  const { services, request } = await startSignedIn(t);
  const routes = routeTable(services);
  assert.ok(routes.length > 45);
  for (const [method, path] of routes) {
    const res = await request(method.toUpperCase(), concrete(path));
    assert.equal(res.status, 401, `${method} ${path}`);
  }
});

test('workers are refused on every administrator route', async (t) => {
  const { services, worker } = await startSignedIn(t);
  const adminRoutes = routeTable(services).filter(([, , permission]) => ADMIN_ONLY.includes(permission));
  assert.ok(adminRoutes.length > 20);
  for (const [method, path] of adminRoutes) {
    const res = await worker(method.toUpperCase(), concrete(path));
    assert.equal(res.status, 403, `${method} ${path}`);
  }
});

test('workers reach everything else', async (t) => {
  const { services, worker } = await startSignedIn(t);
  for (const [method, path, permission] of routeTable(services)) {
    if (!PERMISSIONS.worker.has(permission) || path === '/auth/logout' || path === '/users/:id') continue;
    const res = await worker(method.toUpperCase(), concrete(path), method === 'get' ? undefined : {});
    assert.ok(![401, 403, 500].includes(res.status) || path === '/auth/change-password',
      `${method} ${path} gave ${res.status}`);
  }
});

test('workers can read their own account but no other', async (t) => {
  const { worker, adminUser, workerUser } = await startSignedIn(t);
  const own = await worker('GET', `/users/${workerUser.id}`);
  assert.equal(own.status, 200);
  assert.ok(!JSON.stringify(own.body).includes('hash'));
  assert.equal((await worker('GET', `/users/${adminUser.id}`)).status, 403);
});

test('a role change and a deactivation work at once', async (t) => {
  const { admin, worker, workerUser, request } = await startSignedIn(t);
  await admin('PUT', `/users/${workerUser.id}`, { role: 'admin' });
  assert.equal((await worker('GET', '/users')).status, 401, 'has to sign in again');
  const token = (await request('POST', '/auth/login', { body: WORKER })).body.token;
  assert.equal((await request('GET', '/users', { token })).status, 200);
  await admin('PUT', `/users/${workerUser.id}`, { active: false });
  assert.equal((await request('GET', '/users', { token })).status, 401);
});

test('an active administrator always remains', async (t) => {
  const { admin, adminUser, workerUser } = await startSignedIn(t);
  // A deactivated administrator does not count.
  await admin('PUT', `/users/${workerUser.id}`, { role: 'admin', active: false });
  const demote = await admin('PUT', `/users/${adminUser.id}`, { role: 'worker' });
  assert.equal(demote.body.error, 'LAST_ADMIN');
  assert.equal((await admin('PUT', `/users/${adminUser.id}`, { active: false })).status, 409);
  assert.equal((await admin('DELETE', `/users/${adminUser.id}`)).body.error, 'SELF_DELETION');
});

test('setting a password needs the password of the administrator', async (t) => {
  const { admin, workerUser, request } = await startSignedIn(t);
  const password = 'fresh password 3';
  const url = `/users/${workerUser.id}`;
  assert.equal((await admin('PUT', url, { password })).body.error, 'WRONG_PASSWORD');
  assert.equal((await admin('PUT', url, { password, current_admin_password: ADMIN.password })).status, 200);
  assert.equal((await request('POST', '/auth/login', { body: { ...WORKER, password } })).status, 200);
});

test('ids of deleted users are not given out again', async (t) => {
  const { admin } = await startSignedIn(t);
  const add = async (username) =>
    (await admin('POST', '/users', { name: 'Temp', username, role: 'worker', password: 'temporary pass 9' })).body.id;
  const first = await add('temp-one');
  assert.equal((await admin('DELETE', `/users/${first}`)).status, 204);
  assert.ok((await add('temp-two')) > first);
});

test('usernames are unique regardless of case', async (t) => {
  const { admin } = await startSignedIn(t);
  const res = await admin('POST', '/users', { ...WORKER, username: 'CLERK', role: 'worker' });
  assert.equal(res.body.error, 'USERNAME_TAKEN');
});

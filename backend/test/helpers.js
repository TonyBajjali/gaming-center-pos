const http = require('node:http');
const { loadConfig } = require('../src/config');
const { openDatabase } = require('../src/db/connection');
const { createServices, createApp } = require('../src/app');

const SETUP_CODE = 'test-setup-code-0001';
const ADMIN = { name: 'Test Admin', username: 'boss', password: 'correct horse 1' };
const WORKER = { name: 'Test Worker', username: 'clerk', password: 'battery staple 2' };

/** An app on a random port with an in-memory database and a clock that tests can move. */
async function startApp(t, overrides = {}) {
  const config = { ...loadConfig({}), port: 0, bcryptCost: 4, ...overrides };
  const db = openDatabase(':memory:');
  const time = { now: new Date('2026-03-10T12:00:00') };
  time.advance = (minutes) => { time.now = new Date(time.now.getTime() + minutes * 60_000); };
  const services = createServices({ db, config, setupCode: SETUP_CODE, clock: () => new Date(time.now) });
  const logged = [];
  const app = createApp({ db, config, services, logger: { error: (...args) => logged.push(args) } });
  const server = await new Promise((resolve) => {
    const s = app.listen(0, '127.0.0.1', () => resolve(s));
  });
  t.after(() => new Promise((resolve) => {
    server.closeAllConnections();
    server.close(() => { db.close(); resolve(); });
  }));
  const { port } = server.address();

  async function request(method, path, { token, body, headers } = {}) {
    const res = await fetch(`http://127.0.0.1:${port}${path}`, {
      method,
      headers: {
        ...(body !== undefined && { 'Content-Type': 'application/json' }),
        ...(token && { Authorization: `Bearer ${token}` }),
        ...headers,
      },
      body: body === undefined ? undefined : typeof body === 'string' ? body : JSON.stringify(body),
    });
    const text = await res.text();
    return { status: res.status, headers: res.headers, body: text ? JSON.parse(text) : undefined };
  }

  /** For headers that fetch does not let a caller set, such as Host. */
  const rawRequest = (path, headers) => new Promise((resolve, reject) => {
    http.get({ host: '127.0.0.1', port, path, headers }, (res) => {
      res.resume();
      res.on('end', () => resolve(res.statusCode));
    }).on('error', reject);
  });

  return { app, db, services, time, logged, request, rawRequest, config };
}

/** Same, with an administrator and a worker who are signed in. */
async function startSignedIn(t, overrides) {
  const ctx = await startApp(t, overrides);
  const setup = await ctx.request('POST', '/auth/setup', { body: { ...ADMIN, setup_code: SETUP_CODE } });
  const as = (token) => (method, path, body) => ctx.request(method, path, { token, body });
  const admin = as(setup.body.token);
  const workerUser = (await admin('POST', '/users', { ...WORKER, role: 'worker' })).body;
  const login = await ctx.request('POST', '/auth/login', { body: WORKER });
  return {
    ...ctx, admin, worker: as(login.body.token), adminToken: setup.body.token, workerToken: login.body.token,
    adminUser: setup.body.user, workerUser,
  };
}

let nextPhone = 100;
/** A PC at 3.00 per hour, a product at 1.50 with 10 in stock, and a customer. */
async function addBasics({ admin }) {
  nextPhone += 1;
  const station = (await admin('POST', '/platforms', { name: 'PC', device_label: 'PC 01', hourly_price: 3 })).body;
  const product = (await admin('POST', '/products', { name: 'Cola', category: 'drink', price: 1.5, quantity: 10 })).body;
  const customer = (await admin('POST', '/customers', { name: 'Robin Example', phone: `555-0${nextPhone}` })).body;
  return { station, product, customer };
}

module.exports = { startApp, startSignedIn, addBasics, SETUP_CODE, ADMIN, WORKER };

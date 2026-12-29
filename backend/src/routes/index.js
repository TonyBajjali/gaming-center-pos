const express = require('express');
const { requirePermission } = require('../middleware/auth');
const validate = require('../lib/validate');

/**
 * The complete list of protected endpoints: method, path, permission, handler.
 * A route without a known permission cannot be registered.
 * Fixed paths come before paths with an :id.
 */
function routeTable({ auth, users, customers, platforms, products, sessions, orders, cash, reports }) {
  const id = (req) => validate.id(req.params.id);
  const created = (result) => ({ status: 201, body: result });

  return [
    ['get', '/auth/me', 'account:self', (req) => users.get(req.user, req.user.id)],
    ['post', '/auth/logout', 'account:self', (req) => auth.logout(req.user)],
    ['post', '/auth/change-password', 'account:self', (req) => auth.changeOwnPassword(req.user, req.body), 'sensitive'],

    ['get', '/users', 'users:manage', () => users.list()],
    ['post', '/users', 'users:manage', async (req) => created(await users.create(req.user, req.body))],
    ['get', '/users/:id', 'account:self', (req) => users.get(req.user, id(req))],
    ['put', '/users/:id', 'users:manage', (req) => users.update(req.user, id(req), req.body), 'sensitive'],
    ['delete', '/users/:id', 'users:manage', (req) => users.remove(req.user, id(req))],

    ['get', '/customers', 'customers:read', (req) => customers.list(req.query)],
    ['post', '/customers', 'customers:write', (req) => created(customers.create(req.user, req.body))],
    ['get', '/customers/deleted', 'customers:delete', () => customers.listDeleted()],
    ['get', '/customers/:id', 'customers:read', (req) => customers.get(id(req))],
    ['put', '/customers/:id', 'customers:write', (req) => customers.update(req.user, id(req), req.body)],
    ['delete', '/customers/:id', 'customers:delete', (req) => customers.hardDelete(req.user, id(req))],
    ['post', '/customers/:id/archive', 'customers:delete', (req) => customers.softDelete(req.user, id(req))],

    ['get', '/platforms', 'stations:read', (req) => platforms.list(req.query)],
    ['post', '/platforms', 'stations:manage', (req) => created(platforms.create(req.user, req.body))],
    ['patch', '/platforms/by-name/:name/price', 'stations:manage',
      (req) => platforms.updatePriceByName(req.user, req.params.name, req.body)],
    ['get', '/platforms/:id', 'stations:read', (req) => platforms.get(id(req))],
    ['put', '/platforms/:id', 'stations:manage', (req) => platforms.update(req.user, id(req), req.body)],
    ['patch', '/platforms/:id/price', 'stations:manage', (req) => platforms.updatePrice(req.user, id(req), req.body)],
    ['delete', '/platforms/:id', 'stations:manage', (req) => platforms.remove(req.user, id(req))],

    ['get', '/products', 'products:read', (req) => products.list(req.query)],
    ['post', '/products', 'products:manage', (req) => created(products.create(req.user, req.body))],
    ['get', '/products/:id', 'products:read', (req) => products.get(id(req))],
    ['put', '/products/:id', 'products:manage', (req) => products.update(req.user, id(req), req.body)],
    ['delete', '/products/:id', 'products:manage', (req) => products.remove(req.user, id(req))],

    ['get', '/sessions', 'sessions:read', (req) => sessions.list(req.query)],
    ['get', '/sessions/active', 'sessions:read', () => sessions.listActive()],
    ['post', '/sessions/start', 'sessions:operate', (req) => created(sessions.start(req.user, req.body))],
    ['get', '/sessions/:id', 'sessions:read', (req) => sessions.get(id(req))],
    ['post', '/sessions/:id/stop', 'sessions:operate', (req) => sessions.stop(req.user, id(req), req.body)],
    ['put', '/sessions/:id', 'sessions:correct', (req) => sessions.correct(req.user, id(req), req.body)],
    ['delete', '/sessions/:id', 'sessions:correct', (req) => sessions.remove(req.user, id(req))],

    ['get', '/orders', 'orders:read', (req) => orders.list(req.query)],
    ['post', '/orders/open', 'orders:operate', (req) => created(orders.open(req.user, req.body))],
    ['get', '/orders/:id', 'orders:read', (req) => orders.get(id(req))],
    ['get', '/orders/:id/items', 'orders:read', (req) => orders.items(id(req))],
    ['put', '/orders/:id', 'orders:operate', (req) => orders.update(req.user, id(req), req.body)],
    ['delete', '/orders/:id', 'orders:delete', (req) => orders.remove(req.user, id(req))],
    ['post', '/orders/:id/add-session', 'orders:operate', (req) => orders.addSession(req.user, id(req), req.body)],
    ['delete', '/orders/:id/sessions/:sessionId', 'orders:operate',
      (req) => orders.removeSession(req.user, id(req), validate.id(req.params.sessionId, 'sessionId'))],
    ['post', '/orders/:id/add-product', 'orders:operate', (req) => orders.addProduct(req.user, id(req), req.body)],
    ['post', '/orders/:id/update-product-qty', 'orders:operate',
      (req) => orders.changeProductQuantity(req.user, id(req), req.body)],
    ['post', '/orders/:id/checkout', 'orders:operate', (req) => orders.checkout(req.user, id(req), req.body)],
    ['post', '/orders/:id/undo-checkout', 'orders:operate', (req) => orders.undoCheckout(req.user, id(req))],
    ['post', '/orders/:id/complete', 'orders:operate', (req) => orders.complete(req.user, id(req))],

    ['get', '/cash/payments', 'cash:manage', () => cash.listPayments()],
    ['get', '/cash/report/daily', 'cash:manage', (req) => cash.dailyReport(req.query)],
    ['get', '/cash/report/monthly', 'cash:manage', (req) => cash.monthlyReport(req.query)],
    ['get', '/cash/report/range', 'cash:manage', (req) => cash.rangeReport(req.query)],
    ['get', '/cash/drawer', 'cash:manage', () => cash.drawer()],
    ['post', '/cash/drawer-in', 'cash:manage', (req) => created(cash.drawerIn(req.user, req.body))],
    ['post', '/cash/drawer-out', 'cash:manage', (req) => created(cash.drawerOut(req.user, req.body))],
    ['post', '/cash/close-shift', 'cash:manage', (req) => created(cash.closeShift(req.user, req.body))],

    ['get', '/reports/summary', 'reports:read', (req) => reports.summary(req.query)],
  ];
}

/** Sends a handler's result: a value as 200, { status, body } as given, nothing as 204. */
async function respond(handler, req, res) {
  const result = await handler(req);
  if (result === undefined) return res.status(204).end();
  if (result?.body !== undefined && result.status !== undefined) return res.status(result.status).json(result.body);
  return res.json(result);
}

function createRouter(services, { sensitiveLimiter }) {
  const router = express.Router();
  for (const [method, path, permission, handler, flag] of routeTable(services)) {
    const guards = [requirePermission(permission)];
    if (flag === 'sensitive') guards.push(sensitiveLimiter);
    router[method](path, ...guards, (req, res) => respond(handler, req, res));
  }
  return router;
}

module.exports = { createRouter, routeTable, respond };

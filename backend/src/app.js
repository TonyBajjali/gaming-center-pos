const express = require('express');
const { rateLimit } = require('express-rate-limit');
const { createAudit } = require('./services/audit');
const { createPasswords } = require('./services/passwords');
const { createAuthService } = require('./services/auth');
const { createUserService } = require('./services/users');
const { createCustomerService } = require('./services/customers');
const { createPlatformService } = require('./services/platforms');
const { createProductService } = require('./services/products');
const { createSessionService } = require('./services/sessions');
const { createCashService } = require('./services/cash');
const { createOrderService } = require('./services/orders');
const { createReportService } = require('./services/reports');
const { authenticate } = require('./middleware/auth');
const { securityHeaders, loopbackHostOnly, originPolicy, jsonBodyOnly } = require('./middleware/security');
const { notFoundHandler, errorHandler } = require('./middleware/errors');
const { createRouter, respond } = require('./routes');

/** Builds the services. The clock is a parameter so that tests can move time. */
function createServices({ db, config, setupCode = null, clock = () => new Date() }) {
  const audit = createAudit({ db, clock });
  const passwords = createPasswords({ cost: config.bcryptCost });
  const context = { db, config, clock, audit, passwords, setupCode };
  const cash = createCashService(context);
  const orders = createOrderService({ ...context, cash });
  return {
    auth: createAuthService(context),
    users: createUserService(context),
    customers: createCustomerService(context),
    platforms: createPlatformService(context),
    products: createProductService(context),
    sessions: createSessionService({ ...context, orders }),
    cash,
    orders,
    reports: createReportService(context),
  };
}

function createLimiter(options) {
  return rateLimit({
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    message: { error: 'TOO_MANY_REQUESTS', message: 'Too many attempts. Please wait and try again' },
    ...options,
  });
}

function createApp({ db, config, services, logger = console }) {
  const app = express();
  app.disable('x-powered-by');

  app.use(securityHeaders, loopbackHostOnly, ...originPolicy(config.allowedOrigins));
  app.use(createLimiter({ windowMs: 60_000, limit: config.requestsPerMinute }));
  app.use(jsonBodyOnly, express.json({ limit: '64kb' }));
  app.use((req, res, next) => {
    // Handlers can rely on a plain object.
    if (req.body === undefined || req.body === null || Array.isArray(req.body)) req.body = {};
    next();
  });

  // Counts failures only. Per account, plus a wider cap for guesses spread over many usernames.
  const failures = { windowMs: config.loginWindowMs, skipSuccessfulRequests: true };
  const perAccount = createLimiter({
    ...failures,
    limit: config.loginMaxFailures,
    keyGenerator: (req) => `user:${String(req.body.username ?? '').trim().toLowerCase().slice(0, 64)}`,
  });
  const overall = createLimiter({ ...failures, limit: config.loginMaxFailures * 6 });
  const sensitiveLimiter = createLimiter({
    ...failures,
    limit: config.loginMaxFailures * 2,
    keyGenerator: (req) => `session:${req.user.id}`,
  });

  // Public routes. Everything after authenticate() needs a valid session.
  app.get('/health', (req, res) => {
    db.prepare('SELECT 1').get();
    res.json({ status: 'ok', app: 'gaming-center-pos' });
  });
  app.get('/auth/setup-status', (req, res) => res.json({ needs_setup: services.auth.needsSetup() }));
  app.post('/auth/setup', overall, (req, res) =>
    respond(async () => ({ status: 201, body: await services.auth.setup(req.body) }), req, res));
  app.post('/auth/login', overall, perAccount, (req, res) =>
    respond(() => services.auth.login(req.body), req, res));

  app.use(authenticate(services.auth));
  app.use(createRouter(services, { sensitiveLimiter }));
  app.use(notFoundHandler, errorHandler(logger));
  return app;
}

module.exports = { createServices, createApp };

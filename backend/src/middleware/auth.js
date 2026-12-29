const { AppError, forbidden } = require('../lib/errors');

const WORKER = [
  'account:self', 'stations:read', 'products:read',
  'customers:read', 'customers:write', 'sessions:read', 'sessions:operate',
  'orders:read', 'orders:operate',
];
const ADMIN_ONLY = [
  'users:manage', 'stations:manage', 'products:manage', 'customers:delete',
  'sessions:correct', 'orders:delete', 'cash:manage', 'reports:read',
];
const PERMISSIONS = {
  worker: new Set(WORKER),
  admin: new Set([...WORKER, ...ADMIN_ONLY]),
};

function authenticate(auth) {
  return (req, res, next) => {
    const [scheme, token] = (req.headers.authorization ?? '').split(' ');
    req.user = scheme === 'Bearer' ? auth.authenticate(token) : null;
    next(req.user ? undefined : new AppError(401, 'AUTH_REQUIRED', 'Sign in to continue'));
  };
}

function requirePermission(permission) {
  if (!PERMISSIONS.admin.has(permission)) throw new Error(`Unknown permission: ${permission}`);
  return (req, res, next) => next(PERMISSIONS[req.user.role]?.has(permission) ? undefined : forbidden());
}

module.exports = { authenticate, requirePermission, PERMISSIONS, ADMIN_ONLY };

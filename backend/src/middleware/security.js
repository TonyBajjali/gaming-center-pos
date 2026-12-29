const cors = require('cors');
const { AppError, forbidden } = require('../lib/errors');

const LOOPBACK_NAMES = new Set(['127.0.0.1', 'localhost', '[::1]']);

function securityHeaders(req, res, next) {
  res.set({
    'X-Content-Type-Options': 'nosniff',
    'X-Frame-Options': 'DENY',
    'Referrer-Policy': 'no-referrer',
    'Content-Security-Policy': "default-src 'none'; frame-ancestors 'none'",
    'Cross-Origin-Resource-Policy': 'same-origin',
    'Cache-Control': 'no-store',
  });
  next();
}

/** Blocks DNS rebinding: a web page that points its own domain at 127.0.0.1. */
function loopbackHostOnly(req, res, next) {
  const hostname = (req.headers.host ?? '').replace(/:\d+$/, '').toLowerCase();
  next(LOOPBACK_NAMES.has(hostname) ? undefined : forbidden('Unexpected Host header'));
}

/**
 * The desktop client sends no Origin header; browsers do. Requests from any
 * origin that is not listed are rejected outright, not just left without CORS headers.
 */
function originPolicy(allowedOrigins) {
  const allowed = new Set(allowedOrigins);
  return [
    (req, res, next) => {
      const { origin } = req.headers;
      next(origin === undefined || allowed.has(origin) ? undefined : forbidden('Origin not allowed'));
    },
    cors({
      origin: [...allowed],
      methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'],
      allowedHeaders: ['Authorization', 'Content-Type'],
      maxAge: 600,
    }),
  ];
}

/** A plain HTML form cannot send application/json, so it cannot reach a write route. */
function jsonBodyOnly(req, res, next) {
  const hasBody = req.headers['transfer-encoding'] !== undefined || Number(req.headers['content-length'] ?? 0) > 0;
  if (hasBody && !req.is('application/json')) {
    return next(new AppError(415, 'UNSUPPORTED_MEDIA_TYPE', 'Send the body as application/json'));
  }
  return next();
}

module.exports = { securityHeaders, loopbackHostOnly, originPolicy, jsonBodyOnly };

const crypto = require('node:crypto');
const { AppError } = require('../lib/errors');

function notFoundHandler(req, res, next) {
  next(new AppError(404, 'NOT_FOUND', 'Unknown route'));
}

function toAppError(err) {
  if (err instanceof AppError) return err;
  if (err?.type === 'entity.parse.failed') return new AppError(400, 'INVALID_JSON', 'The body is not valid JSON');
  if (err?.type === 'entity.too.large') return new AppError(413, 'BODY_TOO_LARGE', 'The body is too large');
  if (err instanceof URIError) return new AppError(400, 'INVALID_URL', 'The URL is not valid');
  if (typeof err?.code === 'string' && err.code.startsWith('SQLITE_CONSTRAINT')) {
    return new AppError(409, 'CONFLICT', 'The change conflicts with existing data');
  }
  return null;
}

/** Unexpected errors are logged with an id. The client gets that id and no internals. */
function errorHandler(logger) {
  // Express recognises an error handler by its four parameters.
  // eslint-disable-next-line no-unused-vars
  return (err, req, res, next) => {
    const known = toAppError(err);
    if (known) {
      return res.status(known.status).json({ ...known.extra, error: known.code, message: known.message });
    }
    const requestId = crypto.randomUUID();
    logger.error(`[${requestId}] ${req.method} ${req.path}`, err);
    return res.status(500).json({ error: 'INTERNAL_ERROR', message: 'Something went wrong', request_id: requestId });
  };
}

module.exports = { notFoundHandler, errorHandler };

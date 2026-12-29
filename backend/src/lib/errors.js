/** An error that is safe to show to the client. Everything else becomes a generic 500. */
class AppError extends Error {
  constructor(status, code, message, extra = undefined) {
    super(message);
    this.status = status;
    this.code = code;
    this.extra = extra;
  }
}

const badRequest = (message, code = 'VALIDATION_ERROR') => new AppError(400, code, message);
const forbidden = (message = 'You do not have permission to do this') => new AppError(403, 'FORBIDDEN', message);
const notFound = (what) => new AppError(404, 'NOT_FOUND', `${what} not found`);
const conflict = (code, message, extra) => new AppError(409, code, message, extra);

module.exports = { AppError, badRequest, forbidden, notFound, conflict };

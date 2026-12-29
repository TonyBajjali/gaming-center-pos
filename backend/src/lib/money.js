const { badRequest } = require('./errors');

const MAX_AMOUNT = 1_000_000;

/** Parses a client amount such as 12.5 or "12.50" into whole cents. */
function toCents(value, field, { min = 0 } = {}) {
  const isNumeric =
    typeof value === 'number' || (typeof value === 'string' && /^\d+(\.\d+)?$/.test(value.trim()));
  const amount = isNumeric ? Number(value) : NaN;
  if (!Number.isFinite(amount) || amount < 0 || amount > MAX_AMOUNT) {
    throw badRequest(`${field} must be a number from 0 to ${MAX_AMOUNT}`);
  }
  const cents = Math.round(amount * 100);
  if (Math.abs(amount * 100 - cents) > 1e-6) {
    throw badRequest(`${field} can have at most two decimals`);
  }
  if (cents < min) throw badRequest(`${field} must be greater than zero`);
  return cents;
}

const fromCents = (cents) => (cents === null || cents === undefined ? null : cents / 100);

module.exports = { toCents, fromCents };

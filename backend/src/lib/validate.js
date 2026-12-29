const { badRequest } = require('./errors');

function id(value, field = 'id') {
  const text = typeof value === 'number' ? String(value) : value;
  if (typeof text !== 'string' || !/^[1-9]\d{0,14}$/.test(text)) {
    throw badRequest(`${field} must be a positive whole number`);
  }
  return Number(text);
}

function text(value, field, { min = 1, max = 200 } = {}) {
  if (typeof value !== 'string') throw badRequest(`${field} must be text`);
  const trimmed = value.trim();
  if (trimmed.length < min) {
    throw badRequest(min === 1 ? `${field} is required` : `${field} must have at least ${min} characters`);
  }
  if (trimmed.length > max) throw badRequest(`${field} can have at most ${max} characters`);
  return trimmed;
}

const optionalText = (value, field, options) =>
  value === undefined || value === null || value === '' ? '' : text(value, field, { ...options, min: 0 });

function integer(value, field, { min, max }) {
  if (!Number.isInteger(value) || value < min || value > max) {
    throw badRequest(`${field} must be a whole number from ${min} to ${max}`);
  }
  return value;
}

function boolean(value, field) {
  if (typeof value !== 'boolean') throw badRequest(`${field} must be true or false`);
  return value;
}

function oneOf(value, field, allowed) {
  if (!allowed.includes(value)) throw badRequest(`${field} must be one of: ${allowed.join(', ')}`);
  return value;
}

function date(value, field) {
  const parsed = typeof value === 'string' ? new Date(value) : new Date(NaN);
  if (Number.isNaN(parsed.getTime())) throw badRequest(`${field} must be a valid date`);
  return parsed;
}

/** Digits only, 7 to 15 of them. Spaces, dashes, brackets and a leading + are allowed. */
function phone(value, field = 'phone') {
  const display = text(value, field, { max: 30 });
  const digits = display.replace(/[\s\-()+]/g, '');
  if (!/^\d{7,15}$/.test(digits)) {
    throw badRequest(`${field} must have 7 to 15 digits (spaces, dashes and + are allowed)`);
  }
  return { display, digits };
}

/** Makes user text safe inside a LIKE pattern that uses ESCAPE '\'. */
const likePattern = (value) => `%${String(value).trim().slice(0, 100).replace(/[\\%_]/g, '\\$&')}%`;

module.exports = { id, text, optionalText, integer, boolean, oneOf, date, phone, likePattern };

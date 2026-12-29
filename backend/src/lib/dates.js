const { badRequest } = require('./errors');
const validate = require('./validate');

const DAY_ONLY = /^(\d{4})-(\d{2})-(\d{2})$/;

/** Midnight of a YYYY-MM-DD day in the center's own time zone, not in UTC. */
function localDay(value, field, addDays = 0) {
  const match = DAY_ONLY.exec(value);
  if (match) {
    const [year, month, day] = match.slice(1).map(Number);
    const date = new Date(year, month - 1, day);
    if (date.getMonth() === month - 1 && date.getDate() === day) {
      return new Date(year, month - 1, day + addDays);
    }
  }
  throw badRequest(`${field} must be a valid date`);
}

/** Half-open range [from, to). A day-only end includes that whole day. */
function parseRange({ from, to }) {
  const start = DAY_ONLY.test(from) ? localDay(from, 'from') : validate.date(from, 'from');
  const end = DAY_ONLY.test(to) ? localDay(to, 'to', 1) : validate.date(to, 'to');
  if (end <= start) throw badRequest('to must be after from');
  return { from: start.toISOString(), to: end.toISOString() };
}

function formatLocalDay(date) {
  const two = (n) => String(n).padStart(2, '0');
  return `${date.getFullYear()}-${two(date.getMonth() + 1)}-${two(date.getDate())}`;
}

module.exports = { localDay, parseRange, formatLocalDay };

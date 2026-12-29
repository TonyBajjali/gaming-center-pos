const { badRequest, conflict, notFound } = require('../lib/errors');
const { toCents, fromCents } = require('../lib/money');
const { billableMinutes, sessionPriceCents } = require('../lib/pricing');
const { localDay } = require('../lib/dates');
const validate = require('../lib/validate');

const MAX_BACKDATE_MS = 24 * 3_600_000;
const CLOCK_SKEW_MS = 60_000;

const toApi = (row) => ({
  id: row.id,
  customer_id: row.customer_id,
  platform_id: row.platform_id,
  start_time: row.start_time,
  end_time: row.end_time,
  total_minutes: row.total_minutes,
  price_per_hour: fromCents(row.price_per_hour_cents),
  total_price: fromCents(row.total_price_cents),
  status: row.status,
});

function createSessionService({ db, clock, audit, orders }) {
  const flag = (body, name) => body[name] !== undefined && validate.boolean(body[name], name);

  const find = (id) => {
    const row = db.prepare('SELECT * FROM sessions WHERE id = ?').get(id);
    if (!row) throw notFound('Session');
    return row;
  };
  const assertNotBilled = (id) => {
    if (db.prepare('SELECT 1 FROM order_items WHERE session_id = ?').get(id)) {
      throw conflict('SESSION_IN_USE', 'This session is already on an order');
    }
  };

  /** A manual time may lie up to a day back, and never in the future. */
  function pastTime(value, field, now) {
    const time = validate.date(value, field);
    if (time.getTime() > now.getTime() + CLOCK_SKEW_MS) throw badRequest(`${field} cannot be in the future`);
    return time > now ? now : time;
  }

  return {
    get: (id) => toApi(find(id)),

    listActive: () => db.prepare("SELECT * FROM sessions WHERE status = 'running' ORDER BY id").all().map(toApi),

    list(query) {
      const where = [];
      const params = [];
      const add = (sql, ...values) => { where.push(sql); params.push(...values); };
      if (query.status !== undefined) add('s.status = ?', validate.oneOf(query.status, 'status', ['running', 'finished']));
      if (query.customer_id !== undefined) add('s.customer_id = ?', validate.id(query.customer_id, 'customer_id'));
      if (query.platform_id !== undefined) add('s.platform_id = ?', validate.id(query.platform_id, 'platform_id'));
      if (query.date) {
        add('s.start_time >= ? AND s.start_time < ?',
            localDay(query.date, 'date').toISOString(), localDay(query.date, 'date', 1).toISOString());
      }
      if (query.from) add('s.start_time >= ?', validate.date(query.from, 'from').toISOString());
      if (query.to) add('s.start_time <= ?', validate.date(query.to, 'to').toISOString());
      if (query.customer_name) add("c.name LIKE ? ESCAPE '\\'", validate.likePattern(query.customer_name));
      if (query.platform_label) add("p.device_label LIKE ? ESCAPE '\\'", validate.likePattern(query.platform_label));
      return db
        .prepare(`SELECT s.* FROM sessions s
                  JOIN customers c ON c.id = s.customer_id JOIN platforms p ON p.id = s.platform_id
                  ${where.length ? `WHERE ${where.join(' AND ')}` : ''} ORDER BY s.id`)
        .all(...params)
        .map(toApi);
    },

    /** With open_order, the customer's bill is opened in the same transaction. */
    start(actor, body) {
      const openOrder = flag(body, 'open_order');
      const customerId = validate.id(body.customer_id, 'customer_id');
      const platformId = validate.id(body.platform_id, 'platform_id');
      const now = clock();
      const start = body.start_time === undefined ? now : pastTime(body.start_time, 'start_time', now);
      if (now - start > MAX_BACKDATE_MS) throw badRequest('start_time can be at most 24 hours ago');

      return db.transaction(() => {
        if (!db.prepare('SELECT 1 FROM customers WHERE id = ? AND is_deleted = 0').get(customerId)) {
          throw notFound('Customer');
        }
        const platform = db.prepare('SELECT * FROM platforms WHERE id = ? AND active = 1').get(platformId);
        if (!platform) throw notFound('Station');

        const running = db
          .prepare("SELECT customer_id FROM sessions WHERE platform_id = ? AND status = 'running'")
          .all(platformId);
        if (running.some((s) => s.customer_id === customerId)) {
          throw conflict('ALREADY_PLAYING', 'This customer is already playing on this station');
        }
        if (running.length >= platform.capacity) {
          throw conflict('PLATFORM_BUSY', platform.capacity === 1
            ? 'This station already has a running session'
            : `This station is full (${platform.capacity} players)`);
        }
        // The hourly price is fixed now: a later price change does not affect a running session.
        const { lastInsertRowid } = db
          .prepare(`INSERT INTO sessions (customer_id, platform_id, start_time, price_per_hour_cents, status, started_by)
                    VALUES (?, ?, ?, ?, 'running', ?)`)
          .run(customerId, platformId, start.toISOString(), platform.hourly_price_cents, actor.id);
        audit(actor, 'start', 'session', lastInsertRowid);
        if (openOrder) orders.ensureOpen(actor, customerId);
        return toApi(find(lastInsertRowid));
      }).immediate();
    },

    /**
     * With add_to_order, stopping and billing succeed or fail together, so that
     * no finished session is left without a bill.
     */
    stop(actor, id, body) {
      const addToOrder = flag(body, 'add_to_order');
      const now = clock();
      const end = body.end_time === undefined ? now : pastTime(body.end_time, 'end_time', now);
      return db.transaction(() => {
        const session = find(id);
        if (session.status !== 'running') throw conflict('INVALID_STATE', 'This session is not running');
        const start = new Date(session.start_time);
        if (end < start) throw badRequest('end_time cannot be before the start of the session');
        const minutes = billableMinutes(start, end);
        const total = sessionPriceCents(minutes, session.price_per_hour_cents);
        db.prepare(`UPDATE sessions SET end_time = ?, total_minutes = ?, total_price_cents = ?,
                    status = 'finished', stopped_by = ? WHERE id = ?`)
          .run(end.toISOString(), minutes, total, actor.id, id);
        audit(actor, 'stop', 'session', id, { minutes, total: fromCents(total) });
        if (addToOrder) {
          const order = orders.ensureOpen(actor, session.customer_id);
          orders.addSession(actor, order.id, { session_id: id });
        }
        return toApi(find(id));
      }).immediate();
    },

    /** Corrects a finished, unbilled session. Minutes and price always come from the server. */
    correct(actor, id, body) {
      const now = clock();
      return db.transaction(() => {
        const session = find(id);
        if (session.status !== 'finished') throw conflict('INVALID_STATE', 'Stop the session first');
        assertNotBilled(id);
        if (['start_time', 'end_time', 'price_per_hour'].every((key) => body[key] === undefined)) {
          throw badRequest('Provide start_time, end_time or price_per_hour');
        }
        const start = body.start_time === undefined ? new Date(session.start_time) : pastTime(body.start_time, 'start_time', now);
        const end = body.end_time === undefined ? new Date(session.end_time) : pastTime(body.end_time, 'end_time', now);
        const rate = body.price_per_hour === undefined
          ? session.price_per_hour_cents
          : toCents(body.price_per_hour, 'price_per_hour', { min: 1 });
        if (end < start) throw badRequest('end_time cannot be before start_time');
        const minutes = billableMinutes(start, end);
        db.prepare(`UPDATE sessions SET start_time = ?, end_time = ?, total_minutes = ?,
                    price_per_hour_cents = ?, total_price_cents = ? WHERE id = ?`)
          .run(start.toISOString(), end.toISOString(), minutes, rate, sessionPriceCents(minutes, rate), id);
        audit(actor, 'correct', 'session', id, { before: toApi(session) });
        return toApi(find(id));
      }).immediate();
    },

    remove(actor, id) {
      db.transaction(() => {
        const session = find(id);
        assertNotBilled(id);
        db.prepare('DELETE FROM sessions WHERE id = ?').run(id);
        audit(actor, 'delete', 'session', id, { before: toApi(session) });
      }).immediate();
    },
  };
}

module.exports = { createSessionService };

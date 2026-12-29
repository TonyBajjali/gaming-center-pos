const { badRequest, conflict } = require('../lib/errors');
const { toCents, fromCents } = require('../lib/money');
const { localDay, parseRange, formatLocalDay } = require('../lib/dates');
const validate = require('../lib/validate');

const eventToApi = (row) => ({
  id: row.id, type: row.type, amount: fromCents(row.amount_cents), note: row.note, created_at: row.created_at,
});
const paymentToApi = (row) => ({
  id: row.id,
  order_id: row.order_id,
  receipt_id: row.receipt_id,
  amount: fromCents(row.amount_cents),
  amount_given: fromCents(row.given_cents),
  excess_amount: fromCents(row.given_cents - row.amount_cents),
  created_at: row.created_at,
});

/**
 * Cash is tracked in shifts. One shift is always open. Every cash sale and
 * drawer movement belongs to the shift in which it happened.
 */
function createCashService({ db, clock, audit }) {
  function currentShift() {
    const open = () => db.prepare('SELECT * FROM cash_shifts WHERE is_open = 1').get();
    const shift = open();
    if (shift) return shift;
    db.prepare('INSERT INTO cash_shifts (opened_at) VALUES (?)').run(clock().toISOString());
    return open();
  }

  function totals(shift) {
    const events = db
      .prepare(`SELECT COALESCE(SUM(CASE WHEN type = 'in'  THEN amount_cents END), 0) AS cashIn,
                       COALESCE(SUM(CASE WHEN type = 'out' THEN amount_cents END), 0) AS cashOut
                FROM cash_drawer_events WHERE shift_id = ?`)
      .get(shift.id);
    const sales = db
      .prepare('SELECT COALESCE(SUM(amount_cents), 0) AS cents FROM cash_payments WHERE shift_id = ? AND voided_at IS NULL')
      .get(shift.id).cents;
    return { ...events, sales, balance: shift.opening_cents + sales + events.cashIn - events.cashOut };
  }

  function drawerMovement(type) {
    return (actor, body) => {
      const cents = toCents(body.amount, 'amount', { min: 1 });
      const note = validate.optionalText(body.note, 'note', { max: 200 });
      return db.transaction(() => {
        const shift = currentShift();
        if (type === 'out' && cents > totals(shift).balance) {
          throw conflict('NOT_ENOUGH_CASH', 'The drawer does not contain that much cash');
        }
        const { lastInsertRowid } = db
          .prepare(`INSERT INTO cash_drawer_events (shift_id, type, amount_cents, note, created_at, created_by)
                    VALUES (?, ?, ?, ?, ?, ?)`)
          .run(shift.id, type, cents, note, clock().toISOString(), actor.id);
        audit(actor, `drawer-${type}`, 'cash', lastInsertRowid, { amount: fromCents(cents) });
        return eventToApi(db.prepare('SELECT * FROM cash_drawer_events WHERE id = ?').get(lastInsertRowid));
      }).immediate();
    };
  }

  /** Half-open range of ISO timestamps. */
  function paymentsBetween(from, to) {
    const rows = db
      .prepare(`SELECT * FROM cash_payments WHERE voided_at IS NULL AND created_at >= ? AND created_at < ?
                ORDER BY created_at, id`)
      .all(from, to);
    return {
      totalCash: fromCents(rows.reduce((sum, row) => sum + row.amount_cents, 0)),
      count: rows.length,
      payments: rows.map(paymentToApi),
    };
  }

  return {
    // Used by the order service, inside its transaction.
    recordSale({ receiptId, orderId, amountCents, givenCents, now }) {
      const { lastInsertRowid } = db
        .prepare(`INSERT INTO cash_payments (receipt_id, order_id, shift_id, amount_cents, given_cents, created_at)
                  VALUES (?, ?, ?, ?, ?, ?)`)
        .run(receiptId, orderId, currentShift().id, amountCents, givenCents, now);
      const row = db.prepare('SELECT * FROM cash_payments WHERE id = ?').get(lastInsertRowid);
      return { ...paymentToApi(row), order_total: fromCents(amountCents) };
    },

    voidSale(receiptId, now) {
      const payment = db.prepare('SELECT * FROM cash_payments WHERE receipt_id = ? AND voided_at IS NULL').get(receiptId);
      if (!payment) return; // paid by card
      const shift = currentShift();
      if (payment.shift_id !== shift.id) {
        throw conflict('SHIFT_CLOSED', 'The cash shift of this payment is already closed');
      }
      if (payment.amount_cents > totals(shift).balance) {
        throw conflict('NOT_ENOUGH_CASH', 'The drawer does not contain enough cash to undo this payment');
      }
      db.prepare('UPDATE cash_payments SET voided_at = ? WHERE id = ?').run(now, payment.id);
    },

    listPayments: () =>
      db.prepare('SELECT * FROM cash_payments WHERE voided_at IS NULL ORDER BY created_at, id').all().map(paymentToApi),

    dailyReport({ date }) {
      const day = date === undefined ? formatLocalDay(clock()) : date;
      return { date: day, ...paymentsBetween(localDay(day, 'date').toISOString(), localDay(day, 'date', 1).toISOString()) };
    },

    monthlyReport({ year, month }) {
      const y = Number(year);
      const m = Number(month);
      if (!Number.isInteger(y) || y < 2000 || y > 2100 || !Number.isInteger(m) || m < 1 || m > 12) {
        throw badRequest('year and month are required as numbers');
      }
      return {
        month: `${y}-${String(m).padStart(2, '0')}`,
        ...paymentsBetween(new Date(y, m - 1, 1).toISOString(), new Date(y, m, 1).toISOString()),
      };
    },

    rangeReport(query) {
      const range = parseRange(query);
      return { from: query.from, to: query.to, ...paymentsBetween(range.from, range.to) };
    },

    drawerIn: drawerMovement('in'),
    drawerOut: drawerMovement('out'),

    drawer() {
      return db.transaction(() => {
        const shift = currentShift();
        const sums = totals(shift);
        return {
          shift_id: shift.id,
          opened_at: shift.opened_at,
          opening_balance: fromCents(shift.opening_cents),
          cashSales: fromCents(sums.sales),
          totalIn: fromCents(sums.cashIn),
          totalOut: fromCents(sums.cashOut),
          balance: fromCents(sums.balance),
          events: db.prepare('SELECT * FROM cash_drawer_events WHERE shift_id = ? ORDER BY id').all(shift.id).map(eventToApi),
        };
      }).immediate();
    },

    /** Closes the shift and opens the next one with the counted cash as opening balance. */
    closeShift(actor, body) {
      const countedCents = body.counted_amount === undefined ? null : toCents(body.counted_amount, 'counted_amount');
      const note = validate.optionalText(body.note, 'note', { max: 200 });
      return db.transaction(() => {
        const shift = currentShift();
        const sums = totals(shift);
        const counted = countedCents ?? sums.balance;
        const now = clock().toISOString();
        db.prepare(`UPDATE cash_shifts SET is_open = 0, closed_at = ?, closed_by = ?, expected_cents = ?,
                    counted_cents = ?, note = ? WHERE id = ?`)
          .run(now, actor.id, sums.balance, counted, note, shift.id);
        db.prepare('INSERT INTO cash_shifts (opened_at, opening_cents) VALUES (?, ?)').run(now, counted);
        audit(actor, 'close-shift', 'cash', shift.id, { difference: fromCents(counted - sums.balance) });
        return {
          shift: {
            id: shift.id,
            opened_at: shift.opened_at,
            closed_at: now,
            closed_by: actor.name,
            opening_balance: fromCents(shift.opening_cents),
            closing_balance: fromCents(counted),
            note,
          },
          totalCashPayments: fromCents(sums.sales),
          drawerIn: fromCents(sums.cashIn),
          drawerOut: fromCents(sums.cashOut),
          drawerBalance: fromCents(sums.balance),
          difference: fromCents(counted - sums.balance),
        };
      }).immediate();
    },
  };
}

module.exports = { createCashService };

const { fromCents } = require('../lib/money');
const { parseRange } = require('../lib/dates');

/** Statistics over paid orders, by the day of payment in the center's time zone. */
function createReportService({ db }) {
  return {
    summary(query) {
      const range = parseRange(query);
      const PAID = `o.status IN ('paid', 'completed') AND o.closed_at >= @from AND o.closed_at < @to`;

      const totals = db
        .prepare(`SELECT COUNT(*) AS orders, COALESCE(SUM(subtotal_cents), 0) AS gross,
                         COALESCE(SUM(discount_cents), 0) AS discounts, COALESCE(SUM(total_cents), 0) AS net
                  FROM orders o WHERE ${PAID}`)
        .get(range);
      const byDay = db
        .prepare(`SELECT date(o.closed_at, 'localtime') AS day, COUNT(*) AS orders, SUM(o.total_cents) AS net
                  FROM orders o WHERE ${PAID} GROUP BY day ORDER BY day`)
        .all(range);
      const byMethod = db
        .prepare(`SELECT o.payment_method AS method, COUNT(*) AS orders, SUM(o.total_cents) AS net
                  FROM orders o WHERE ${PAID} GROUP BY method ORDER BY net DESC`)
        .all(range);
      const byStation = db
        .prepare(`SELECT p.name AS station_type, COUNT(*) AS sessions, SUM(s.total_minutes) AS minutes,
                         SUM(i.line_total_cents) AS gross
                  FROM order_items i JOIN orders o ON o.id = i.order_id
                  JOIN sessions s ON s.id = i.session_id JOIN platforms p ON p.id = s.platform_id
                  WHERE ${PAID} GROUP BY p.name ORDER BY gross DESC`)
        .all(range);
      const topProducts = db
        .prepare(`SELECT pr.id AS product_id, pr.name, SUM(i.quantity) AS quantity, SUM(i.line_total_cents) AS gross
                  FROM order_items i JOIN orders o ON o.id = i.order_id JOIN products pr ON pr.id = i.product_id
                  WHERE ${PAID} GROUP BY pr.id ORDER BY gross DESC, pr.name LIMIT 10`)
        .all(range);

      const money = (rows, key) => rows.map((row) => ({ ...row, [key]: fromCents(row[key]) }));
      return {
        ...range,
        orders: totals.orders,
        gross_sales: fromCents(totals.gross),
        discounts: fromCents(totals.discounts),
        net_sales: fromCents(totals.net),
        average_order: totals.orders ? fromCents(Math.round(totals.net / totals.orders)) : 0,
        by_day: money(byDay, 'net'),
        by_payment_method: money(byMethod, 'net'),
        by_station_type: money(byStation, 'gross'),
        top_products: money(topProducts, 'gross'),
      };
    },
  };
}

module.exports = { createReportService };

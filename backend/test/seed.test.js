const assert = require('node:assert/strict');
const { test } = require('node:test');
const { loadConfig } = require('../src/config');
const { openDatabase } = require('../src/db/connection');
const { seed } = require('../scripts/seed-demo');

const config = { ...loadConfig({}), bcryptCost: 4 };
const passwords = { admin: 'seed test one', worker: 'seed test two' };

for (const now of [new Date(2026, 2, 10, 15, 0), new Date(2026, 2, 10, 0, 5)]) {
  test(`demo data is consistent and invented (at ${now.toTimeString().slice(0, 5)})`, async (t) => {
    const db = openDatabase(':memory:');
    t.after(() => db.close());
    await seed({ db, config, now, passwords });
    const value = (sql) => Object.values(db.prepare(sql).get())[0];

    assert.ok(value("SELECT COUNT(*) FROM orders WHERE status = 'paid'") > 200);
    assert.equal(value("SELECT COUNT(*) FROM sessions WHERE status = 'running'"), 5);
    assert.equal(value(`SELECT COUNT(*) FROM orders o WHERE o.subtotal_cents <>
      (SELECT COALESCE(SUM(line_total_cents), 0) FROM order_items i WHERE i.order_id = o.id)`), 0);
    assert.equal(value('SELECT COUNT(*) FROM orders WHERE total_cents <> subtotal_cents - discount_cents'), 0);
    assert.equal(value(`SELECT COUNT(*) FROM orders WHERE created_at > '${now.toISOString()}'`), 0);
    assert.equal(value("SELECT COUNT(*) FROM customers WHERE phone NOT GLOB '555-01[0-9][0-9]'"), 0);
    assert.equal(value('SELECT COUNT(*) FROM cash_shifts WHERE is_open = 0 AND expected_cents <> counted_cents'), 0);
    // On one PC, two sessions never overlap.
    assert.equal(value(`SELECT COUNT(*) FROM sessions a JOIN sessions b ON a.platform_id = b.platform_id AND a.id < b.id
      JOIN platforms p ON p.id = a.platform_id AND p.capacity = 1
      WHERE a.start_time < COALESCE(b.end_time, '9') AND b.start_time < COALESCE(a.end_time, '9')`), 0);
    await assert.rejects(seed({ db, config, now, passwords }), /not empty/);
  });
}

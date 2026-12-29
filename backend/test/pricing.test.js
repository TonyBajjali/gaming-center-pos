const assert = require('node:assert/strict');
const { test } = require('node:test');
const { billableMinutes, sessionPriceCents, orderTotalCents } = require('../src/lib/pricing');
const { toCents, fromCents } = require('../src/lib/money');
const { parseRange, localDay } = require('../src/lib/dates');

test('playing time is rounded to the nearest minute', () => {
  const start = new Date('2026-03-10T12:00:00Z');
  const after = (seconds) => billableMinutes(start, new Date(start.getTime() + seconds * 1000));
  assert.deepEqual([0, 29, 30, 60, 89, 90, 5400].map(after), [0, 0, 1, 1, 1, 2, 90]);
});

test('session price is proportional and rounded up to a whole unit', () => {
  const cases = [
    // minutes, price per hour, expected (all in cents)
    [60, 300, 300], [90, 300, 500], [30, 300, 200], [20, 300, 100], [21, 300, 200], [1, 300, 100], [0, 300, 0],
    [45, 250, 200], [120, 275, 600],
  ];
  for (const [minutes, rate, expected] of cases) {
    assert.equal(sessionPriceCents(minutes, rate), expected, `${minutes} min at ${rate}`);
  }
});

test('no combination is charged more than exact arithmetic allows', () => {
  for (let rate = 50; rate <= 1500; rate += 10) {
    for (let minutes = 0; minutes <= 300; minutes += 1) {
      const units = sessionPriceCents(minutes, rate) / 100;
      const exact = BigInt(minutes) * BigInt(rate); // price * 6000, without fractions
      assert.ok(BigInt(units) * 6000n >= exact);
      assert.ok(units === 0 || BigInt(units - 1) * 6000n < exact);
    }
  }
});

test('a discount never makes a total negative', () => {
  assert.equal(orderTotalCents(1000, 250), 750);
  assert.equal(orderTotalCents(100, 250), 0);
});

test('amounts are exact cents', () => {
  assert.equal(toCents(0.1, 'x') + toCents(0.2, 'x'), 30);
  assert.equal(toCents('12.50', 'x'), 1250);
  assert.equal(toCents(1.15, 'x'), 115);
  assert.equal(fromCents(1999), 19.99);
  for (const bad of [-1, 1.005, NaN, Infinity, 'abc', '', ' ', '1e3', null, undefined, true, [], 1_000_001]) {
    assert.throws(() => toCents(bad, 'x'), { status: 400 }, String(bad));
  }
  assert.throws(() => toCents(0, 'x', { min: 1 }), { status: 400 });
});

test('days follow the local time zone and impossible dates are refused', () => {
  const { from, to } = parseRange({ from: '2026-03-10', to: '2026-03-10' });
  assert.equal(from, new Date(2026, 2, 10).toISOString());
  assert.equal(to, new Date(2026, 2, 11).toISOString());
  assert.throws(() => localDay('2026-02-30', 'date'), { status: 400 });
  assert.throws(() => parseRange({ from: '2026-03-10', to: '2026-03-01' }), { status: 400 });
  assert.throws(() => parseRange({}), { status: 400 });
});

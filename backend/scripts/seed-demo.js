/**
 * Fills an empty database with invented demonstration data.
 *
 *   npm run seed:demo              into an empty database
 *   npm run seed:demo -- --reset   delete the existing demo database first
 *
 * The script runs the real services over about a month of simulated opening
 * hours, so every total, stock level and cash shift is consistent. It refuses to
 * touch a database that holds anything other than demo data.
 *
 * All people are fictional. Phone numbers use 555-01xx, reserved for fiction.
 */
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
require('dotenv').config({ path: path.join(__dirname, '..', '.env'), quiet: true });

const { loadConfig } = require('../src/config');
const { openDatabase, assertOwnDatabase } = require('../src/db/connection');
const { createServices } = require('../src/app');

const HISTORY_DAYS = 30;
const MINUTE = 60_000;

const FIRST_NAMES = ['Alex', 'Robin', 'Sam', 'Jamie', 'Casey', 'Morgan', 'Taylor', 'Jordan', 'Riley', 'Avery',
  'Quinn', 'Rowan', 'Skyler', 'Emery', 'Finley', 'Harper', 'Kendall', 'Logan', 'Parker', 'Reese'];
const LAST_NAMES = ['Example', 'Sample', 'Testfield', 'Mockwell', 'Demoson', 'Placeholt', 'Fictor', 'Stubbs'];
const NOTES = ['', '', '', 'Prefers a corner PC', 'Plays racing games', 'Tournament player', 'Comes with a group'];

const STATIONS = [
  ...Array.from({ length: 10 }, (_, i) => ['PC', `PC ${String(i + 1).padStart(2, '0')}`, i < 6 ? 2 : 3]),
  ...Array.from({ length: 6 }, (_, i) => ['Console A', `Console A${i + 1}`, 4]),
  ...Array.from({ length: 4 }, (_, i) => ['Console B', `Console B${i + 1}`, 4]),
  ['VIP 1', 'VIP 1 Console', 8], ['VIP 1', 'VIP 1 PC', 7],
  ['VIP 2', 'VIP 2 Console', 8], ['VIP 2', 'VIP 2 PC', 7],
];
const PRODUCTS = [
  ['Still Water', 'drink', 0.75, 60], ['Cola Can', 'drink', 1.5, 60], ['Orange Juice', 'drink', 2, 40],
  ['Iced Tea', 'drink', 1.75, 40], ['Energy Drink', 'drink', 2.5, 48], ['Coffee', 'drink', 1.25, 80],
  ['Potato Chips', 'snack', 1, 50], ['Salted Nuts', 'snack', 1.5, 30], ['Chocolate Bar', 'snack', 1.25, 50],
  ['Popcorn', 'snack', 1.5, 30], ['Toasted Sandwich', 'snack', 3.5, 25], ['Headset Rental', 'other', 1, 12],
];

/** Small seeded generator (mulberry32): the same history on every run. */
function createRandom(seed) {
  let state = seed;
  const next = () => {
    state = (state + 0x6d2b79f5) | 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  const int = (min, max) => min + Math.floor(next() * (max - min + 1));
  return { next, int, pick: (list) => list[int(0, list.length - 1)] };
}

/** Plans one day of visits, so that no station or customer is booked twice at once. */
function planDay(random, dayStart, { stations, customers }) {
  const weekend = [0, 5, 6].includes(dayStart.getDay());
  const at = (hours, minutes = 0) => dayStart.getTime() + (hours * 60 + minutes) * MINUTE;
  const freeFrom = new Map();
  const events = [];
  for (let i = random.int(weekend ? 16 : 9, weekend ? 26 : 16); i > 0; i -= 1) {
    const start = at(10, random.int(0, 10 * 60));
    const end = start + random.int(35, 170) * MINUTE + random.int(0, 59) * 1000;
    const customer = random.pick(customers);
    const station = random.pick(stations);
    const busy = [`c${customer.id}`, `s${station.id}`];
    // Bookings are kept as whole intervals, because visits are not planned in order.
    const overlaps = busy.some((key) => (freeFrom.get(key) ?? []).some(([a, b]) => start < b && end > a));
    if (overlaps) continue;
    const checkoutAt = end + random.int(1, 9) * MINUTE;
    for (const key of busy) freeFrom.set(key, [...(freeFrom.get(key) ?? []), [start, checkoutAt + MINUTE]]);
    const visit = { customer, station };
    events.push(
      { time: start, type: 'start', visit },
      { time: start + random.int(10, 30) * MINUTE, type: 'snack', visit },
      { time: end, type: 'stop', visit },
      { time: checkoutAt, type: 'checkout', visit });
  }
  return events.sort((a, b) => a.time - b.time);
}

async function seed({ db, config, now = new Date(), passwords, log = () => {} }) {
  if (db.prepare('SELECT 1 FROM users LIMIT 1').get()) throw new Error('The database is not empty');
  // Marked first, so that --reset also cleans up after an interrupted run.
  db.prepare("INSERT OR REPLACE INTO app_meta (key, value) VALUES ('demo', '1')").run();
  let time = now.getTime();
  const random = createRandom(4310);
  const services = createServices({ db, config, clock: () => new Date(time), setupCode: 'demo-data-script' });
  const { auth, users, platforms, products, customers, sessions, orders, cash } = services;

  const day = (offset) => new Date(now.getFullYear(), now.getMonth(), now.getDate() + offset);
  time = day(-HISTORY_DAYS).getTime() + 8 * 60 * MINUTE;

  const { user: admin } = await auth.setup({
    setup_code: 'demo-data-script', name: 'Demo Administrator', username: 'demo-admin', password: passwords.admin,
  });
  const cashier = await users.create(admin, {
    name: 'Demo Cashier', username: 'demo-cashier', phone: '555-0199', role: 'worker', password: passwords.worker,
  });

  const stationRows = STATIONS.map(([name, label, price]) =>
    platforms.create(admin, { name, device_label: label, hourly_price: price }));
  const productRows = PRODUCTS.map(([name, category, price, quantity]) =>
    products.create(admin, { name, category, price, quantity }));
  const customerRows = Array.from({ length: 40 }, (_, i) => customers.create(cashier, {
    name: `${FIRST_NAMES[i % FIRST_NAMES.length]} ${LAST_NAMES[(i * 3 + Math.floor(i / 20)) % LAST_NAMES.length]}`,
    phone: `555-01${String(i + 1).padStart(2, '0')}`,
    notes: random.pick(NOTES),
  }));
  cash.drawerIn(admin, { amount: 100, note: 'Starting change' });

  const orderSnacks = (orderId) => {
    for (let i = random.int(0, 2); i > 0; i -= 1) {
      const product = random.pick(productRows);
      if (products.get(product.id).quantity >= 3) {
        orders.addProduct(cashier, orderId, { product_id: product.id, quantity: random.int(1, 2) });
      }
    }
  };
  const pay = (orderId) => {
    const { order } = orders.get(orderId);
    const discount = random.next() < 0.12 ? Math.min(order.subtotal, random.pick([0.5, 1, 1.5, 2])) : 0;
    const total = order.subtotal - discount;
    const method = random.next() < 0.75 ? 'cash' : 'card';
    orders.checkout(cashier, orderId, {
      payment_method: method,
      discount_amount: discount,
      ...(method === 'cash' && { amount_given: Math.ceil(total / 5) * 5 }),
    });
  };
  const run = {
    start({ visit }) {
      visit.orderId = orders.open(cashier, { customer_id: visit.customer.id }).id;
      visit.sessionId = sessions.start(cashier, { customer_id: visit.customer.id, platform_id: visit.station.id }).id;
    },
    snack: ({ visit }) => orderSnacks(visit.orderId),
    stop({ visit }) {
      sessions.stop(cashier, visit.sessionId, {});
      orders.addSession(cashier, visit.orderId, { session_id: visit.sessionId });
    },
    checkout: ({ visit }) => pay(visit.orderId),
  };

  for (let offset = -HISTORY_DAYS; offset < 0; offset += 1) {
    const start = day(offset);
    // Restock before opening.
    time = start.getTime() + 9 * 60 * MINUTE;
    for (const [index, product] of productRows.entries()) {
      if (products.get(product.id).quantity < 10) {
        products.update(admin, product.id, { quantity: PRODUCTS[index][3] });
      }
    }
    for (const event of planDay(random, start, { stations: stationRows, customers: customerRows })) {
      time = event.time;
      run[event.type](event);
    }
    // Close the till: most of the cash goes to the safe.
    time = start.getTime() + 23.5 * 60 * MINUTE;
    const surplus = cash.drawer().balance - 100;
    if (surplus > 0) cash.drawerOut(admin, { amount: surplus, note: 'Moved to the safe' });
    cash.closeShift(admin, { note: 'End of day' });
  }

  // Today: two people have paid, five are playing, one has only ordered a snack.
  const free = [...customerRows];
  const nextCustomer = () => free.splice(random.int(0, free.length - 1), 1)[0];
  const visits = [
    ['Console A2', 128], ['PC 09', 95, 'paid'], ['PC 01', 74], ['Console B4', 60, 'paid'], ['VIP 1 Console', 55],
    ['Console B1', 41], ['PC 04', 22],
  ].map(([label, minutes, paid]) => {
    time = now.getTime() - minutes * MINUTE;
    const visit = { customer: nextCustomer(), station: stationRows.find((s) => s.device_label === label), paid };
    run.start({ visit });
    run.snack({ visit });
    return visit;
  });
  time = now.getTime();
  for (const visit of visits.filter((v) => v.paid)) {
    run.stop({ visit });
    run.checkout({ visit });
  }
  const waiting = orders.open(cashier, { customer_id: nextCustomer().id });
  orders.addProduct(cashier, waiting.id, { product_id: productRows[5].id, quantity: 1 });

  log(`Created ${customerRows.length} customers, ${stationRows.length} stations, ${productRows.length} products and `
    + `${db.prepare('SELECT COUNT(*) AS n FROM orders').get().n} orders.`);
}

function isDemo(db) {
  return db.prepare("SELECT 1 FROM app_meta WHERE key = 'demo'").get() !== undefined;
}

function removeDemoDatabase(file) {
  if (!fs.existsSync(file)) return;
  assertOwnDatabase(file);
  const db = openDatabase(file);
  const demo = isDemo(db);
  const empty = !db.prepare('SELECT 1 FROM users LIMIT 1').get();
  db.close();
  if (!demo && !empty) throw new Error('This database does not hold demo data, so it is not deleted');
  for (const suffix of ['', '-wal', '-shm']) fs.rmSync(file + suffix, { force: true });
}

async function main() {
  const config = loadConfig();
  if (process.argv.includes('--reset')) removeDemoDatabase(config.dbFile);
  const passwords = {
    admin: process.env.GCPOS_DEMO_ADMIN_PASSWORD || crypto.randomBytes(9).toString('base64url'),
    worker: process.env.GCPOS_DEMO_WORKER_PASSWORD || crypto.randomBytes(9).toString('base64url'),
  };
  const db = openDatabase(config.dbFile);
  try {
    if (db.prepare('SELECT 1 FROM users LIMIT 1').get()) {
      throw new Error(isDemo(db)
        ? 'Demo data already exists. Use --reset to create it again'
        : 'This database is already in use, so no demo data is added');
    }
    console.log(`Writing demo data to ${config.dbFile}`);
    await seed({ db, config, passwords, log: console.log });
  } finally {
    db.close();
  }
  console.log('\nSign in with one of these accounts. The passwords are shown only now:\n');
  if (process.env.GCPOS_DEMO_ADMIN_PASSWORD) console.log('  demo-admin    (password from GCPOS_DEMO_ADMIN_PASSWORD)');
  else console.log(`  demo-admin    ${passwords.admin}`);
  if (process.env.GCPOS_DEMO_WORKER_PASSWORD) console.log('  demo-cashier  (password from GCPOS_DEMO_WORKER_PASSWORD)');
  else console.log(`  demo-cashier  ${passwords.worker}`);
}

module.exports = { seed, removeDemoDatabase };

if (require.main === module) {
  main().catch((err) => {
    console.error(err.message);
    process.exit(1);
  });
}

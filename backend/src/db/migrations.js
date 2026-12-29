/**
 * Ordered schema migrations, tracked with PRAGMA user_version.
 * Money is stored as whole cents and timestamps as ISO 8601 UTC text.
 * Never edit a released migration: append a new one.
 */
const MIGRATIONS = [
  `
  CREATE TABLE app_meta (
    key   TEXT PRIMARY KEY,
    value TEXT NOT NULL
  );

  CREATE TABLE users (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    name          TEXT NOT NULL,
    username      TEXT NOT NULL COLLATE NOCASE UNIQUE,
    password_hash TEXT NOT NULL,
    phone         TEXT,
    role          TEXT NOT NULL CHECK (role IN ('admin', 'worker')),
    active        INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0, 1)),
    created_at    TEXT NOT NULL,
    updated_at    TEXT
  );

  CREATE TABLE auth_sessions (
    token_hash   TEXT PRIMARY KEY,
    user_id      INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at   INTEGER NOT NULL,
    last_seen_at INTEGER NOT NULL,
    expires_at   INTEGER NOT NULL
  );
  CREATE INDEX idx_auth_sessions_user ON auth_sessions(user_id);

  CREATE TABLE customers (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    name         TEXT NOT NULL,
    phone        TEXT NOT NULL,
    phone_digits TEXT NOT NULL,
    notes        TEXT NOT NULL DEFAULT '',
    created_at   TEXT NOT NULL,
    updated_at   TEXT,
    created_by   INTEGER REFERENCES users(id) ON DELETE SET NULL,
    is_deleted   INTEGER NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1)),
    deleted_at   TEXT,
    deleted_by   INTEGER REFERENCES users(id) ON DELETE SET NULL
  );
  CREATE UNIQUE INDEX uq_customers_active_phone ON customers(phone_digits) WHERE is_deleted = 0;

  CREATE TABLE platforms (
    id                 INTEGER PRIMARY KEY AUTOINCREMENT,
    name               TEXT NOT NULL,
    device_label       TEXT NOT NULL COLLATE NOCASE,
    hourly_price_cents INTEGER NOT NULL CHECK (hourly_price_cents > 0),
    capacity           INTEGER NOT NULL CHECK (capacity > 0),
    active             INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0, 1))
  );
  CREATE UNIQUE INDEX uq_platforms_active_label ON platforms(device_label) WHERE active = 1;

  CREATE TABLE products (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    name        TEXT NOT NULL COLLATE NOCASE,
    category    TEXT NOT NULL CHECK (category IN ('drink', 'snack', 'other')),
    price_cents INTEGER NOT NULL CHECK (price_cents >= 0),
    quantity    INTEGER NOT NULL DEFAULT 0 CHECK (quantity >= 0),
    active      INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0, 1)),
    created_at  TEXT NOT NULL,
    updated_at  TEXT
  );
  CREATE UNIQUE INDEX uq_products_active_name ON products(name) WHERE active = 1;

  CREATE TABLE sessions (
    id                   INTEGER PRIMARY KEY AUTOINCREMENT,
    customer_id          INTEGER NOT NULL REFERENCES customers(id),
    platform_id          INTEGER NOT NULL REFERENCES platforms(id),
    start_time           TEXT NOT NULL,
    end_time             TEXT,
    total_minutes        INTEGER CHECK (total_minutes >= 0),
    price_per_hour_cents INTEGER NOT NULL CHECK (price_per_hour_cents > 0),
    total_price_cents    INTEGER CHECK (total_price_cents >= 0),
    status               TEXT NOT NULL CHECK (status IN ('running', 'finished')),
    started_by           INTEGER REFERENCES users(id) ON DELETE SET NULL,
    stopped_by           INTEGER REFERENCES users(id) ON DELETE SET NULL,
    CHECK (status = 'running' OR (end_time IS NOT NULL AND total_minutes IS NOT NULL
           AND total_price_cents IS NOT NULL))
  );
  CREATE INDEX idx_sessions_customer ON sessions(customer_id);
  CREATE INDEX idx_sessions_start ON sessions(start_time);
  CREATE UNIQUE INDEX uq_sessions_running ON sessions(platform_id, customer_id) WHERE status = 'running';

  CREATE TABLE orders (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    customer_id    INTEGER NOT NULL REFERENCES customers(id),
    status         TEXT NOT NULL DEFAULT 'open'
                   CHECK (status IN ('open', 'paid', 'completed', 'cancelled')),
    subtotal_cents INTEGER NOT NULL DEFAULT 0 CHECK (subtotal_cents >= 0),
    discount_cents INTEGER NOT NULL DEFAULT 0 CHECK (discount_cents >= 0),
    total_cents    INTEGER NOT NULL DEFAULT 0 CHECK (total_cents >= 0),
    created_at     TEXT NOT NULL,
    updated_at     TEXT,
    closed_at      TEXT,
    payment_method TEXT CHECK (payment_method IN ('cash', 'card')),
    note           TEXT,
    created_by     INTEGER REFERENCES users(id) ON DELETE SET NULL,
    closed_by      INTEGER REFERENCES users(id) ON DELETE SET NULL
  );
  CREATE UNIQUE INDEX uq_orders_one_open ON orders(customer_id) WHERE status = 'open';
  CREATE INDEX idx_orders_customer ON orders(customer_id);
  CREATE INDEX idx_orders_closed ON orders(closed_at);

  CREATE TABLE order_items (
    id               INTEGER PRIMARY KEY AUTOINCREMENT,
    order_id         INTEGER NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    item_type        TEXT NOT NULL CHECK (item_type IN ('session', 'product')),
    session_id       INTEGER REFERENCES sessions(id),
    product_id       INTEGER REFERENCES products(id),
    quantity         INTEGER NOT NULL CHECK (quantity > 0),
    unit_price_cents INTEGER NOT NULL CHECK (unit_price_cents >= 0),
    line_total_cents INTEGER NOT NULL CHECK (line_total_cents = quantity * unit_price_cents),
    created_at       TEXT NOT NULL,
    CHECK ((item_type = 'session' AND session_id IS NOT NULL AND product_id IS NULL AND quantity = 1)
        OR (item_type = 'product' AND product_id IS NOT NULL AND session_id IS NULL))
  );
  CREATE INDEX idx_order_items_order ON order_items(order_id);
  CREATE INDEX idx_order_items_product ON order_items(product_id);
  -- A session can be billed once, on one order.
  CREATE UNIQUE INDEX uq_order_items_session ON order_items(session_id) WHERE session_id IS NOT NULL;

  CREATE TABLE cash_shifts (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    is_open         INTEGER NOT NULL DEFAULT 1 CHECK (is_open IN (0, 1)),
    opened_at       TEXT NOT NULL,
    closed_at       TEXT,
    closed_by       INTEGER REFERENCES users(id) ON DELETE SET NULL,
    opening_cents   INTEGER NOT NULL DEFAULT 0,
    expected_cents  INTEGER,
    counted_cents   INTEGER,
    note            TEXT
  );
  CREATE UNIQUE INDEX uq_cash_shifts_open ON cash_shifts(is_open) WHERE is_open = 1;

  CREATE TABLE receipts (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    order_id       INTEGER NOT NULL REFERENCES orders(id),
    subtotal_cents INTEGER NOT NULL,
    discount_cents INTEGER NOT NULL,
    total_cents    INTEGER NOT NULL,
    payment_method TEXT NOT NULL,
    created_at     TEXT NOT NULL,
    created_by     INTEGER REFERENCES users(id) ON DELETE SET NULL,
    voided_at      TEXT,
    voided_by      INTEGER REFERENCES users(id) ON DELETE SET NULL
  );
  -- At most one valid receipt per order.
  CREATE UNIQUE INDEX uq_receipts_valid ON receipts(order_id) WHERE voided_at IS NULL;

  CREATE TABLE cash_payments (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    receipt_id   INTEGER NOT NULL REFERENCES receipts(id),
    order_id     INTEGER NOT NULL REFERENCES orders(id),
    shift_id     INTEGER NOT NULL REFERENCES cash_shifts(id),
    amount_cents INTEGER NOT NULL CHECK (amount_cents >= 0),
    given_cents  INTEGER NOT NULL CHECK (given_cents >= amount_cents),
    created_at   TEXT NOT NULL,
    voided_at    TEXT
  );
  CREATE INDEX idx_cash_payments_created ON cash_payments(created_at);
  CREATE INDEX idx_cash_payments_shift ON cash_payments(shift_id);

  CREATE TABLE cash_drawer_events (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    shift_id     INTEGER NOT NULL REFERENCES cash_shifts(id),
    type         TEXT NOT NULL CHECK (type IN ('in', 'out')),
    amount_cents INTEGER NOT NULL CHECK (amount_cents > 0),
    note         TEXT NOT NULL DEFAULT '',
    created_at   TEXT NOT NULL,
    created_by   INTEGER REFERENCES users(id) ON DELETE SET NULL
  );
  CREATE INDEX idx_cash_drawer_shift ON cash_drawer_events(shift_id);

  CREATE TABLE audit_log (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    created_at TEXT NOT NULL,
    user_id    INTEGER REFERENCES users(id) ON DELETE SET NULL,
    action     TEXT NOT NULL,
    entity     TEXT NOT NULL,
    entity_id  INTEGER,
    details    TEXT
  );
  CREATE INDEX idx_audit_created ON audit_log(created_at);
  `,
];

function migrate(db) {
  const current = db.pragma('user_version', { simple: true });
  if (current > MIGRATIONS.length) {
    throw new Error('The database was created by a newer version of this app');
  }
  for (let version = current; version < MIGRATIONS.length; version += 1) {
    db.transaction(() => {
      db.exec(MIGRATIONS[version]);
      db.pragma(`user_version = ${version + 1}`);
    }).immediate();
  }
}

module.exports = { migrate };

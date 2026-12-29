# Database

One SQLite file: `%LOCALAPPDATA%\GamingCenterPOS\gaming-center-pos.db`. Another folder can be
set with `GCPOS_DATA_DIR`. The schema is in
[backend/src/db/migrations.js](../backend/src/db/migrations.js).

```mermaid
erDiagram
  users ||--o{ auth_sessions : "signs in"
  customers ||--o{ sessions : plays
  platforms ||--o{ sessions : "is used in"
  customers ||--o{ orders : has
  orders ||--o{ order_items : contains
  sessions |o--o| order_items : "is billed once"
  products ||--o{ order_items : "is sold as"
  orders ||--o{ receipts : "is paid by"
  receipts ||--o| cash_payments : "in cash"
  cash_shifts ||--o{ cash_payments : receives
  cash_shifts ||--o{ cash_drawer_events : records
  users ||--o{ audit_log : causes
```

| Table | Content |
| --- | --- |
| `users` | Accounts with a bcrypt hash, a role and an active flag |
| `auth_sessions` | SHA-256 hash of each token, last activity and expiry |
| `customers` | Name, phone, notes. Deleting hides the row, because past orders refer to it |
| `platforms` | Stations with type, label, hourly price and capacity |
| `products` | Price and stock |
| `sessions` | Playing time with the hourly price at the start |
| `orders`, `order_items` | Bills and their lines, with the unit price at the time of sale |
| `receipts` | One per payment. An undone payment is marked as voided |
| `cash_shifts`, `cash_payments`, `cash_drawer_events` | The cash drawer |
| `audit_log` | Who did what: sign-ins, discounts, cancellations, price and user changes |
| `app_meta` | Marks a demo database |

## Rules the database enforces itself

- One open order per customer, one running session per customer and station.
- A session appears on at most one order.
- One valid receipt per order, one open cash shift.
- Stock, prices and totals cannot be negative. A line total equals quantity times price.
- Active phone numbers, station labels, product names and usernames are unique.

## Conventions

- **Money** is stored as whole cents, so no amount depends on floating-point rounding.
- **Time** is ISO 8601 text in UTC.
- **Writes** run in immediate transactions, with foreign keys on and WAL mode.
- **Migrations** run at start, each in its own transaction, counted in `PRAGMA user_version`.
  A database from a newer version is refused.
- **Ownership.** The app writes its own `application_id` into the SQLite header. Before it
  opens an existing file it reads the first 100 bytes. A file of another program is refused
  and stays unchanged.

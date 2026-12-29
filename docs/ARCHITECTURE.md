# Architecture

Two processes run on one Windows computer. The desktop client never touches the database.
It only talks to the API, and the API decides what is allowed and what things cost.

```mermaid
flowchart LR
  subgraph PC["One Windows computer"]
    UI["Flutter client<br/>screens, AppState"] -->|"HTTP + JSON<br/>127.0.0.1:4310<br/>Bearer token"| MW
    subgraph API["Node.js API"]
      MW["Middleware<br/>host, origin, limits, sign-in, permission"] --> SV["Services<br/>rules and transactions"]
    end
    SV --> DB[("SQLite file<br/>WAL mode")]
  end
```

## API

A request passes these steps in order:

1. **Transport checks** (`middleware/security.js`): loopback host name, allowed origin,
   request limit, JSON body of at most 64 KB.
2. **Sign-in** (`middleware/auth.js`): the token is looked up, and the user's role and
   status are read again on every request.
3. **Permission**: every protected route is one row in the table in `routes/index.js`, with
   its permission. A route without a known permission stops the server from starting.
4. **Service** (`services/*.js`): validation, rules and one database transaction.
5. **Errors** (`middleware/errors.js`): known errors get a code and a message. Unexpected
   ones are logged with an id, and the client sees only that id.

Services receive the database, the configuration and a **clock**. The tests move that clock
to check session expiry, the 20-minute undo and day boundaries without waiting.

### Rules worth knowing

- **Session price.** Playing time is rounded to the nearest minute. The price is
  proportional and rounded up to the next whole currency unit. 75 minutes at 2.00 an hour
  is 2.50, so the customer pays 3.00. The hourly price is fixed when the session starts.
- **One open order per customer**, guaranteed by a partial unique index.
- **Stopping and billing are one step.** If the session cannot be put on the bill, it keeps
  running, so no finished session is left without a bill.
- **Checkout** checks that nobody on the order is still playing, that the order is not empty
  and that the cash is enough. It then writes the receipt, the cash payment and the new
  status in one transaction.
- **Undo** opens a paid order again. It voids the receipt and payment and never deletes them.
  It works for 20 minutes after checkout, for cash only while the same cash shift is open.
  Marking an order as completed does not change this.
- **Cash shifts.** One shift is always open. Closing it stores expected and counted cash, and
  the counted amount opens the next shift.
- **Days** in reports follow the computer's time zone. Timestamps are stored in UTC.

## Client

- `AppState` holds the data and every operation. An operation returns `null` on success or a
  message to show. After a change it reloads what the server changed, so prices, totals and
  stock are never calculated twice.
- `ApiClient` is the only place that makes requests. It holds the token in memory, never on
  disk. When the server ends the session, the app returns to the lock screen.
- `StationPage` serves the PCs, both console areas and the VIP rooms. `SalesPage` is the shared
  frame of the station and food pages.
- `BackendProcess` starts the API in a packaged build and closes its input to stop it. The
  API watches that input, so it also stops if the app crashes.

## Project structure

```text
backend/
  src/
    config.js          settings from GCPOS_* variables only
    app.js, index.js   assembly and start
    db/                connection, ownership check, migrations
    lib/               money, pricing, dates, validation
    middleware/        transport checks, sign-in, errors
    routes/index.js    the complete route and permission table
    services/          one file per area
  scripts/             demo data, secret scan
  test/                API tests against a real server and database
app/
  lib/                 screens, dialogs, AppState
    models/            data classes
    services/          API client, sign-in, backend process, window
  test/                unit and widget tests with a fake API
  windows/             native window
.github/workflows/     tests and secret scan on GitHub
.githooks/             secret scan before a commit
docs/                  documentation and screenshots
scripts/               Windows packaging
```

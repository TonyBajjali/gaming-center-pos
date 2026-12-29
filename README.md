# Gaming Center POS & Management System

A Windows desktop point of sale for a gaming center: timed station sessions, food
and drinks, one bill per customer, a cash drawer, and reports. It runs entirely on
one computer, with a Flutter client and a local Node.js API over SQLite.

This is a portfolio edition that originated from real-world business software. Branding is
neutral, and every name, phone number and sale shown here is generated.

![Home](docs/screenshots/home.png)

| Stations and open bills | Order |
| --- | --- |
| ![Open orders](docs/screenshots/open-orders.png) | ![Order](docs/screenshots/order.png) |
| **Reports** | **Cash drawer** |
| ![Reports](docs/screenshots/reports.png) | ![Cash drawer](docs/screenshots/cash-drawer.png) |

More in [docs/screenshots](docs/screenshots).

## Features

- **Stations.** PCs, two console areas and two VIP rooms, each with an hourly price.
  Live occupancy and running timers.
- **Sessions.** Start now or up to 24 hours back, stop now or at a chosen time. The
  server measures the time and calculates the price.
- **Orders.** Each customer has one open bill that collects sessions and products.
  Discounts, cash or card, change calculation. A payment can be undone for 20
  minutes, a cash payment only while its cash shift is open.
- **Products and stock.** Stock goes down when an item is added and back up when it is
  removed. It can never be oversold.
- **Customers.** Search, notes, and a recycle bin with undo for 20 minutes.
- **Cash.** The drawer is tracked in shifts: opening balance, cash sales, money in and
  out, and the difference between expected and counted cash.
- **Reports.** Sales per day, by station type and by product, for administrators.
- **Users.** Administrator and worker roles, enforced by the server.
- **Unattended screens.** The app locks after a period without activity.

## Technology

| Part | Used |
| --- | --- |
| Desktop client | Flutter 3.38, Dart 3.10; `http` is the only runtime package |
| API | Node.js 24 LTS, Express 5 |
| Database | SQLite through better-sqlite3, WAL mode |
| Security | bcryptjs, express-rate-limit, cors, random session tokens stored as hashes |
| Tests | `node:test` for the API, `flutter_test` for the client |

## Run it

You need Windows 10 or 11 and:

- [Node.js](https://nodejs.org) **24 LTS**, supported until April 2028. Node.js 22 LTS works
  too, until its support ends in April 2027. Other versions are not supported. Run `npm ci`
  again after switching versions, because the SQLite module is specific to each one.
- [Flutter](https://docs.flutter.dev/get-started/install/windows/desktop) 3.38.
- Visual Studio with the "Desktop development with C++" workload.

**1. Start the API with demo data**

```powershell
cd backend
npm ci
npm run seed:demo
npm start
```

`seed:demo` creates 40 invented customers, 24 stations, 12 products and a month of
sales. It prints the passwords of `demo-admin` and `demo-cashier` once. They are random
on every run. `npm run seed:demo -- --reset` starts over, and refuses to delete a
database that does not hold demo data.

**2. Start the desktop app** in a second terminal

```powershell
cd app
flutter pub get --enforce-lockfile
flutter run -d windows
```

**Start with an empty database instead.** Skip `seed:demo`. The API prints a one-time
setup code, and the app asks for it when you create the administrator. There is no
default account.

### Build a self-contained folder

```powershell
powershell -ExecutionPolicy Bypass -File scripts\package-windows.ps1
```

`dist\GamingCenterPOS` then holds the app, the API and Node.js. The app starts the API
by itself and stops it on exit.

### Settings

Every setting is optional and listed in [backend/.env.example](backend/.env.example).
Data is stored in `%LOCALAPPDATA%\GamingCenterPOS`. The currency symbol is chosen when
building: `flutter build windows --dart-define=CURRENCY=€`.

## Test it

```powershell
cd backend; npm test                 # 84 tests
cd ..\app;  flutter analyze; flutter test   # 40 tests
```

The API tests start a real server on a free port with a temporary database. They cover
sign-in and session expiry, permissions on every route, pricing, discounts, checkout,
rollback after a failure in the middle of a transaction, cash shifts, isolation from other
programs, and the secret scan. The client tests cover models, the API client, application state and the
main dialogs.

GitHub Actions runs the same tests and a secret scan on every push to `main` and every pull
request. The workflows are in [.github/workflows](.github/workflows).

## Documentation

- [Architecture and project structure](docs/ARCHITECTURE.md)
- [Database](docs/DATABASE.md)
- [API](docs/API.md)
- [Security](docs/SECURITY.md)
- [Third-party software](THIRD_PARTY_NOTICES.md)

## Engineering highlights

- **One place decides.** The API checks the permission of every route, and it alone
  calculates prices, totals and stock.
- **Consistent money.** Amounts are whole cents. Checkout is one transaction: receipt, cash
  payment, order and audit entry are all written, or none is.
- **Rules in the database.** Constraints guarantee one open bill per customer, one bill per
  session and one open cash shift.
- **Traceable corrections.** An undone payment is marked as voided and stays on record.
- **Safe start.** There is no default account. The first administrator is created with a
  one-time code.
- **Testable time.** Services receive a clock, so tests check session expiry and time limits
  without waiting.
- **Clean shutdown.** The packaged app starts and stops its API, and the API also stops if
  the app crashes.

## Known limits

- One computer only. The API refuses to listen on a network address because it has no TLS.
- The client supports Windows.
- The database file is not encrypted. Anyone with access to the Windows account can read
  it, so use disk encryption.
- The customer recycle bin and undo are kept in memory. A customer who is still in the bin
  when the app closes is active again at the next start. Customers deleted from the bin stay
  in the database as hidden rows that administrators can list but not restore.
- There is no built-in backup, receipt printing or card terminal. "Card" only records how
  the customer paid.

## AI assistance

An AI coding assistant, Claude by Anthropic, did a substantial part of the work on this
edition: analysis, code, tests, documentation and screenshots. The maintainer set the goals
and limits and decides what is published.

## Contributors and license

See [CONTRIBUTORS.md](CONTRIBUTORS.md). To report a vulnerability, see
[Security](docs/SECURITY.md#reporting-a-vulnerability). No license has been chosen yet, so all
rights are reserved for now.

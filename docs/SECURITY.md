# Security

## Reporting a vulnerability

Please do not describe a vulnerability in a public issue, pull request or discussion.

1. Open the **Security** tab of this repository and choose **Report a vulnerability**. Only
   the maintainer can read the report.
2. If that button is not there, open an issue that only asks for a private way to get in
   touch, without any details.

Helpful in a report: the affected version or commit, the steps to reproduce it, and what an
attacker could gain. Please use the demo data and never real customer data.

Only the latest version on the `main` branch gets fixes. This is a portfolio project
maintained in spare time, so there is no guaranteed response time and no bounty.

## What is protected, and from whom

The app holds customer names, phone numbers, sales and cash records on one shared computer.
The design considers a worker who tries to do more than the role allows, a web page opened
on the same computer, another program on the same computer, and someone who gets a copy of
the database file.

It does **not** protect against a person who controls the Windows account. That person can
read or replace the database file. Use separate Windows accounts and disk encryption.

## Sign-in

- **No default account.** The first administrator is created with a random one-time code that
  only the person at the computer has. It works once, also when two requests arrive together.
- **Passwords** need at least 10 characters, may not contain the username, and a few very
  common ones are refused. They are stored with bcrypt, cost 12.
- **Tokens** are 256 random bits. The database holds only their SHA-256 hash. The client keeps
  the token in memory.
- **Expiry.** A session ends after 30 minutes without activity and after 12 hours in any case.
  Logging out ends it on the server.
- **Immediate effect.** Role and status are read on every request. Changing a role, resetting a
  password or disabling an account ends that user's sessions.
- **Guessing.** Five failures lock a username for 15 minutes, also on localhost. A wider limit
  covers guesses spread over many usernames. A wrong name and a wrong password get the same
  answer and take equally long.

The lock has two known limits. Someone at the computer can block a username for 15 minutes on
purpose. And the failed attempts are counted in memory, so restarting the API clears the lock.
In the packaged app, closing and reopening the app does that. The wider limit is cleared in the
same way. The cost of each bcrypt check and the password rules still slow guessing down.

## Permissions

The server checks a permission on every route. The client hides what a role cannot use, but
that is only for convenience.

| | Worker | Administrator |
| --- | --- | --- |
| Start and stop sessions, sell, check out, undo a payment within 20 minutes | Yes | Yes |
| Add and edit customers | Yes | Yes |
| Give a discount or cancel an open order | Yes, written to the audit log | Yes, written to the audit log |
| Correct sessions, delete orders or customers | | Yes |
| Stations, products, prices | | Yes |
| Cash drawer, shifts, reports | | Yes |
| Users | | Yes |

Workers may give any discount up to the full amount. The audit log records it, but there is no
approval step and no screen for the log yet.

At least one active administrator always remains.

## The API and the network

- It listens on loopback only and refuses other addresses, because it has no TLS.
- Requests with an unknown `Origin` are refused before anything runs. The default list is empty.
- Requests with a foreign `Host` header are refused, which stops DNS rebinding.
- Bodies must be JSON and at most 64 KB. A plain HTML form cannot send that.
- All SQL uses parameters. Every input has a type, a length and a range.
- Unexpected errors return an id and no internal details.

## Data isolation

- Settings are read only from variables that start with `GCPOS_`. General names such as `PORT`
  or `DB_PATH`, which another program may have set, are ignored.
- The app has its own data folder, file name and port.
- A database that this app did not create is refused before SQLite opens it.
- Resetting demo data works only on a database marked as demo data.

## Secrets in the repository

There are none, and the app needs none. `.gitignore` covers settings, databases and keys. A
hook scans the staged content, exactly what the commit will hold, and refuses it on a finding.
Turn it on once per clone:

```sh
git config core.hooksPath .githooks
```

`npm run check:secrets` in `backend` scans the files on disk by hand. On GitHub a workflow
scans every push and pull request, including all earlier commits.

The scan knows common file names and key formats. It does not find every secret: images and
other binary files are checked by name only, and passwords without quotes are not recognized.

## Tests

`backend/test` checks these rules against a running server: `auth`, `authorization` (every
route, without a session and as a worker), `http-security`, `isolation` and `secret-scan`. The
project has not had an independent security review.

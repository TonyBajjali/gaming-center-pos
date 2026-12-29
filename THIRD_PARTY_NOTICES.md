# Third-party software

The only third-party source in this repository is the Windows runner in `app/windows`, which
Flutter generated and this project adapted. It contains no third-party images or fonts. The
packages below are installed when the project is built.

## API (npm)

| Package | License |
| --- | --- |
| [bcryptjs](https://www.npmjs.com/package/bcryptjs) 3.0.3 | BSD-3-Clause |
| [better-sqlite3](https://www.npmjs.com/package/better-sqlite3) 12.5.0, includes SQLite (public domain) | MIT |
| [cors](https://www.npmjs.com/package/cors) 2.8.5 | MIT |
| [dotenv](https://www.npmjs.com/package/dotenv) 17.2.3 | BSD-2-Clause |
| [express](https://www.npmjs.com/package/express) 5.2.1 | MIT |
| [express-rate-limit](https://www.npmjs.com/package/express-rate-limit) 8.7.6 | MIT |

Their own dependencies use the MIT, ISC, BSD-2-Clause, BSD-3-Clause and Apache-2.0 licenses, or
offer a choice that includes one of them. None uses a copyleft license.

## Desktop client (Dart and Flutter)

| Package | License |
| --- | --- |
| [Flutter](https://github.com/flutter/flutter) and the generated Windows runner | BSD-3-Clause |
| [http](https://pub.dev/packages/http) | BSD-3-Clause |
| Material Icons font, added by the Flutter build | Apache-2.0 |

The other packages in `pubspec.lock` use the BSD-3-Clause license, except `clock`, `fake_async`
and `material_color_utilities`, which use Apache-2.0.

The logo, background and window icon were made for this project.

## When you give a built copy to someone

`scripts/package-windows.ps1` puts Node.js into the folder. Include the
[Node.js license](https://github.com/nodejs/node/blob/main/LICENSE) as `node\LICENSE`. The
script copies it if it is next to your `node.exe` and warns you if it is not. The licenses of
the Flutter packages are part of the build (`NOTICES.Z`), and the npm packages carry their own.

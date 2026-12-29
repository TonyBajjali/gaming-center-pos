const crypto = require('node:crypto');
const path = require('node:path');
// Read from the backend folder, whatever the current directory is.
require('dotenv').config({ path: path.join(__dirname, '..', '.env'), quiet: true });

const { loadConfig } = require('./config');
const { openDatabase } = require('./db/connection');
const { createServices, createApp } = require('./app');

function main() {
  const config = loadConfig();
  const db = openDatabase(config.dbFile);
  const setupCode = config.setupCode ?? crypto.randomBytes(12).toString('base64url');
  const services = createServices({ db, config, setupCode });
  const app = createApp({ db, config, services });

  const server = app.listen(config.port, config.host, (err) => {
    if (err) {
      console.error(`Could not listen on ${config.host}:${config.port}: ${err.code ?? err.message}`);
      db.close();
      process.exit(1);
    }
    console.log(`Gaming Center POS API on http://${config.host}:${server.address().port}`);
    console.log(`Database: ${config.dbFile}`);
    if (services.auth.needsSetup() && !config.setupCode) {
      console.log(`\nFirst run: create the administrator in the app with this one-time setup code:\n\n  ${setupCode}\n`);
    }
  });

  const stop = () => server.close(() => { db.close(); process.exit(0); });
  // A server started by the desktop app must not outlive it, even after a crash.
  if (process.env.GCPOS_EXIT_WITH_PARENT === '1') process.stdin.on('end', stop).resume();
  process.on('SIGINT', stop);
  process.on('SIGTERM', stop);
}

try {
  main();
} catch (err) {
  console.error(err.message);
  process.exit(1);
}

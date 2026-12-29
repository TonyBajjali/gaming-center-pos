const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const Database = require('better-sqlite3');
const { loadConfig } = require('../src/config');
const { openDatabase, ForeignDatabaseError } = require('../src/db/connection');
const { removeDemoDatabase } = require('../scripts/seed-demo');

function tempDir(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'gcpos-test-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  return dir;
}
const digest = (file) => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');

test('settings of other programs are ignored', () => {
  const base = loadConfig({ LOCALAPPDATA: path.resolve('/data') });
  const polluted = loadConfig({
    LOCALAPPDATA: path.resolve('/data'),
    PORT: '4000', DB_PATH: 'C:/other/local.db', DATABASE_URL: 'other', DATA_DIR: 'C:/other', HOST: '0.0.0.0',
  });
  assert.deepEqual(polluted, base);
  assert.equal(base.port, 4310);
  assert.equal(path.basename(base.dbFile), 'gaming-center-pos.db');
  assert.equal(path.basename(base.dataDir), 'GamingCenterPOS');
});

test('the API can only listen on this computer', () => {
  for (const host of ['0.0.0.0', '192.168.1.5', '::']) {
    assert.throws(() => loadConfig({ GCPOS_HOST: host }), /loopback/);
  }
});

test('invalid settings stop the start', () => {
  assert.throws(() => loadConfig({ GCPOS_PORT: '99999' }), /GCPOS_PORT/);
  assert.throws(() => loadConfig({ GCPOS_SETUP_CODE: 'short' }), /GCPOS_SETUP_CODE/);
});

test('a database of another program is refused and stays unchanged', (t) => {
  const file = path.join(tempDir(t), 'gaming-center-pos.db');
  const other = new Database(file);
  other.exec('CREATE TABLE customers (id INTEGER PRIMARY KEY, name TEXT)');
  other.close();
  const before = digest(file);

  assert.throws(() => openDatabase(file), ForeignDatabaseError);
  assert.throws(() => removeDemoDatabase(file), ForeignDatabaseError);
  assert.equal(digest(file), before);
  assert.deepEqual(fs.readdirSync(path.dirname(file)), ['gaming-center-pos.db']);
});

test('a file that is not a database is refused', (t) => {
  const file = path.join(tempDir(t), 'gaming-center-pos.db');
  fs.writeFileSync(file, 'just some text');
  assert.throws(() => openDatabase(file), ForeignDatabaseError);
  assert.equal(fs.readFileSync(file, 'utf8'), 'just some text');
});

test('its own database opens again with the data intact', (t) => {
  const file = path.join(tempDir(t), 'nested', 'gaming-center-pos.db');
  const first = openDatabase(file);
  first.prepare("INSERT INTO app_meta VALUES ('k', 'v')").run();
  first.close();
  const second = openDatabase(file);
  assert.equal(second.prepare("SELECT value FROM app_meta WHERE key = 'k'").get().value, 'v');
  second.close();
});

test('resetting demo data never deletes a real database', (t) => {
  const file = path.join(tempDir(t), 'gaming-center-pos.db');
  const db = openDatabase(file);
  db.prepare("INSERT INTO users (name, username, password_hash, role, created_at) VALUES ('A', 'a', 'x', 'admin', 'now')").run();
  db.close();
  assert.throws(() => removeDemoDatabase(file), /does not hold demo data/);
  assert.ok(fs.existsSync(file));
});

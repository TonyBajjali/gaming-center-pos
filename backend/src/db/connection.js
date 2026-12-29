const fs = require('node:fs');
const path = require('node:path');
const Database = require('better-sqlite3');
const { migrate } = require('./migrations');

// "GCPS". Stored in the SQLite header to mark files created by this app.
const APPLICATION_ID = 0x47435053;
const SQLITE_MAGIC = 'SQLite format 3\0';

class ForeignDatabaseError extends Error {
  constructor(file, reason) {
    super(`Refusing to open ${file}: ${reason}`);
    this.name = 'ForeignDatabaseError';
  }
}

/**
 * Makes sure an existing file was created by this app before SQLite touches it.
 * Only the 100-byte header is read, with plain file I/O: opening a foreign
 * database through SQLite could already create or change its -wal/-shm files.
 */
function assertOwnDatabase(file) {
  let fd;
  try {
    fd = fs.openSync(file, 'r');
  } catch (err) {
    if (err.code === 'ENOENT') return;
    throw err;
  }
  try {
    const header = Buffer.alloc(100);
    const length = fs.readSync(fd, header, 0, 100, 0);
    if (length === 0) return;
    if (length < 100 || header.toString('latin1', 0, 16) !== SQLITE_MAGIC) {
      throw new ForeignDatabaseError(file, 'it is not a SQLite database');
    }
    if (header.readUInt32BE(68) !== APPLICATION_ID) {
      throw new ForeignDatabaseError(file, 'it belongs to another application');
    }
  } finally {
    fs.closeSync(fd);
  }
}

function openDatabase(file) {
  const inMemory = file === ':memory:';
  if (!inMemory) {
    fs.mkdirSync(path.dirname(file), { recursive: true });
    assertOwnDatabase(file);
  }

  const db = new Database(file);
  // Before WAL mode, so that the id reaches the main file and not only the log.
  if (db.pragma('application_id', { simple: true }) !== APPLICATION_ID) {
    db.pragma(`application_id = ${APPLICATION_ID}`);
  }
  db.pragma('journal_mode = WAL');
  db.pragma('foreign_keys = ON');
  db.pragma('busy_timeout = 5000');
  migrate(db);
  return db;
}

module.exports = { openDatabase, assertOwnDatabase, ForeignDatabaseError, APPLICATION_ID };

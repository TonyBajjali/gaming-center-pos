const os = require('node:os');
const path = require('node:path');

const APP_DIR_NAME = 'GamingCenterPOS';
const DB_FILE_NAME = 'gaming-center-pos.db';
const LOOPBACK_HOSTS = new Set(['127.0.0.1', 'localhost', '::1']);

function defaultDataDir(env) {
  if (process.platform === 'win32') {
    const base = env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local');
    return path.join(base, APP_DIR_NAME);
  }
  return path.join(env.XDG_DATA_HOME || path.join(os.homedir(), '.local', 'share'), APP_DIR_NAME);
}

function intInRange(env, name, fallback, min, max) {
  const raw = env[name];
  if (raw === undefined || raw === '') return fallback;
  const value = Number(raw);
  if (!Number.isInteger(value) || value < min || value > max) {
    throw new Error(`${name} must be a whole number from ${min} to ${max}`);
  }
  return value;
}

/**
 * Reads configuration from GCPOS_* variables only. Unprefixed names such as
 * DB_PATH or PORT are deliberately ignored: another program on the same machine
 * may have set them, and this app must never open that program's database.
 */
function loadConfig(env = process.env) {
  const host = env.GCPOS_HOST || '127.0.0.1';
  if (!LOOPBACK_HOSTS.has(host)) {
    throw new Error('GCPOS_HOST must be a loopback address: the API has no TLS');
  }

  const setupCode = env.GCPOS_SETUP_CODE || null;
  if (setupCode !== null && setupCode.length < 16) {
    throw new Error('GCPOS_SETUP_CODE must be at least 16 characters');
  }

  const dataDir = path.resolve(env.GCPOS_DATA_DIR || defaultDataDir(env));
  return {
    host,
    port: intInRange(env, 'GCPOS_PORT', 4310, 0, 65535),
    dataDir,
    dbFile: path.join(dataDir, DB_FILE_NAME),
    allowedOrigins: (env.GCPOS_ALLOWED_ORIGINS || '')
      .split(',')
      .map((o) => o.trim())
      .filter(Boolean),
    sessionIdleMs: intInRange(env, 'GCPOS_SESSION_IDLE_MINUTES', 30, 1, 24 * 60) * 60_000,
    sessionMaxMs: intInRange(env, 'GCPOS_SESSION_MAX_HOURS', 12, 1, 24 * 7) * 3_600_000,
    setupCode,
    bcryptCost: 12,
    loginMaxFailures: 5,
    loginWindowMs: 15 * 60_000,
    requestsPerMinute: 600,
  };
}

module.exports = { loadConfig, DB_FILE_NAME, APP_DIR_NAME };

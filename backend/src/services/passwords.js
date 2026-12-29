const bcrypt = require('bcryptjs');
const { badRequest } = require('../lib/errors');

const MIN_LENGTH = 10;
const MAX_BYTES = 72; // bcrypt ignores everything after 72 bytes
const COMMON = new Set([
  'password12', 'password123', '1234567890', 'qwertyuiop', 'administrator', 'letmein123', 'welcome123',
]);

function assertAcceptable(password, username = '') {
  if (typeof password !== 'string' || password.length < MIN_LENGTH) {
    throw badRequest(`Password must have at least ${MIN_LENGTH} characters`, 'WEAK_PASSWORD');
  }
  if (Buffer.byteLength(password) > MAX_BYTES) {
    throw badRequest(`Password can have at most ${MAX_BYTES} bytes`, 'WEAK_PASSWORD');
  }
  const lower = password.toLowerCase();
  if (COMMON.has(lower) || /^(.)\1+$/.test(password) || (username && lower.includes(username.toLowerCase()))) {
    throw badRequest('Password is too easy to guess', 'WEAK_PASSWORD');
  }
}

function createPasswords({ cost }) {
  // Compared against when the username is unknown, so that both cases take equally long.
  const dummyHash = bcrypt.hash('no user has this password', cost);
  return {
    assertAcceptable,
    hash: (password) => bcrypt.hash(password, cost),
    async verify(password, hash) {
      const known = typeof hash === 'string';
      const matches = await bcrypt.compare(String(password), known ? hash : await dummyHash);
      return known && matches;
    },
  };
}

module.exports = { createPasswords, MIN_LENGTH };

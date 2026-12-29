const crypto = require('node:crypto');
const { AppError, badRequest, conflict } = require('../lib/errors');
const validate = require('../lib/validate');

const TOKEN_PATTERN = /^[A-Za-z0-9_-]{43}$/;
const LAST_SEEN_WRITE_INTERVAL_MS = 30_000;

const hashToken = (token) => crypto.createHash('sha256').update(token).digest('hex');

function safeEqual(a, b) {
  const digest = (value) => crypto.createHash('sha256').update(String(value)).digest();
  return crypto.timingSafeEqual(digest(a), digest(b));
}

const publicUser = (row) => ({
  id: row.id,
  name: row.name,
  username: row.username,
  role: row.role,
  active: !!row.active,
});

function createAuthService({ db, config, clock, audit, passwords, setupCode }) {
  const invalidLogin = () => new AppError(401, 'INVALID_CREDENTIALS', 'Incorrect username or password');
  const hasUsers = () => !!db.prepare('SELECT 1 FROM users LIMIT 1').get();

  function issueSession(user) {
    const token = crypto.randomBytes(32).toString('base64url');
    const now = clock().getTime();
    const expiresAt = now + config.sessionMaxMs;
    db.prepare('DELETE FROM auth_sessions WHERE expires_at <= ? OR last_seen_at <= ?')
      .run(now, now - config.sessionIdleMs);
    // Only a hash is stored: reading the database does not give usable tokens.
    db.prepare(`INSERT INTO auth_sessions (token_hash, user_id, created_at, last_seen_at, expires_at)
                VALUES (?, ?, ?, ?, ?)`).run(hashToken(token), user.id, now, now, expiresAt);
    return { user: publicUser(user), token, expires_at: new Date(expiresAt).toISOString() };
  }

  return {
    needsSetup: () => !hasUsers(),

    /** Creates the first administrator. Works once, and only with the one-time setup code. */
    async setup(body) {
      if (hasUsers()) throw conflict('ALREADY_SET_UP', 'The administrator account already exists');
      if (!setupCode || !safeEqual(body.setup_code ?? '', setupCode)) {
        throw new AppError(403, 'INVALID_SETUP_CODE', 'The setup code is not correct');
      }
      const name = validate.text(body.name, 'name', { max: 80 });
      const username = validate.text(body.username, 'username', { min: 3, max: 40 });
      passwords.assertAcceptable(body.password, username);
      const passwordHash = await passwords.hash(body.password);

      return db.transaction(() => {
        // Checked again: another request may have finished while the hash was computed.
        if (hasUsers()) throw conflict('ALREADY_SET_UP', 'The administrator account already exists');
        const { lastInsertRowid } = db
          .prepare(`INSERT INTO users (name, username, password_hash, role, created_at)
                    VALUES (?, ?, ?, 'admin', ?)`)
          .run(name, username, passwordHash, clock().toISOString());
        const user = db.prepare('SELECT * FROM users WHERE id = ?').get(lastInsertRowid);
        audit(user, 'setup', 'user', user.id);
        return issueSession(user);
      }).immediate();
    },

    async login(body) {
      if (typeof body.username !== 'string' || typeof body.password !== 'string') {
        throw badRequest('username and password are required');
      }
      const user = db.prepare('SELECT * FROM users WHERE username = ?').get(body.username.trim());
      const ok = await passwords.verify(body.password.slice(0, 200), user?.password_hash);
      // A disabled account gets the same answer as a wrong password.
      if (!ok || !user.active) throw invalidLogin();
      return db.transaction(() => {
        audit(user, 'login', 'user', user.id);
        return issueSession(user);
      }).immediate();
    },

    /** Returns the signed-in user, or null. Role and status are read fresh on every request. */
    authenticate(token) {
      if (typeof token !== 'string' || !TOKEN_PATTERN.test(token)) return null;
      const tokenHash = hashToken(token);
      const row = db
        .prepare(`SELECT s.token_hash, s.last_seen_at, s.expires_at, u.*
                  FROM auth_sessions s JOIN users u ON u.id = s.user_id
                  WHERE s.token_hash = ?`)
        .get(tokenHash);
      if (!row) return null;

      const now = clock().getTime();
      if (now >= row.expires_at || now - row.last_seen_at >= config.sessionIdleMs || !row.active) {
        db.prepare('DELETE FROM auth_sessions WHERE token_hash = ?').run(tokenHash);
        return null;
      }
      if (now - row.last_seen_at >= LAST_SEEN_WRITE_INTERVAL_MS) {
        db.prepare('UPDATE auth_sessions SET last_seen_at = ? WHERE token_hash = ?').run(now, tokenHash);
      }
      return { ...publicUser(row), tokenHash };
    },

    logout(actor) {
      db.prepare('DELETE FROM auth_sessions WHERE token_hash = ?').run(actor.tokenHash);
    },

    async changeOwnPassword(actor, body) {
      const row = db.prepare('SELECT * FROM users WHERE id = ?').get(actor.id);
      if (!(await passwords.verify(body.current_password ?? '', row.password_hash))) {
        throw new AppError(403, 'WRONG_PASSWORD', 'The current password is not correct');
      }
      passwords.assertAcceptable(body.new_password, row.username);
      const passwordHash = await passwords.hash(body.new_password);
      db.transaction(() => {
        db.prepare('UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ?')
          .run(passwordHash, clock().toISOString(), actor.id);
        db.prepare('DELETE FROM auth_sessions WHERE user_id = ? AND token_hash <> ?')
          .run(actor.id, actor.tokenHash);
        audit(actor, 'change-password', 'user', actor.id);
      }).immediate();
    },
  };
}

module.exports = { createAuthService };

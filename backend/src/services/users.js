const { AppError, badRequest, conflict, forbidden, notFound } = require('../lib/errors');
const validate = require('../lib/validate');

const ROLES = ['admin', 'worker'];
const COLUMNS = 'id, name, username, phone, role, active, created_at, updated_at';
const toApi = (row) => ({ ...row, phone: row.phone ?? '', active: !!row.active });

function createUserService({ db, clock, audit, passwords }) {
  const find = (id) => {
    const row = db.prepare(`SELECT ${COLUMNS} FROM users WHERE id = ?`).get(id);
    if (!row) throw notFound('User');
    return row;
  };

  const assertUsernameFree = (username, exceptId = 0) => {
    if (db.prepare('SELECT 1 FROM users WHERE username = ? AND id <> ?').get(username, exceptId)) {
      throw conflict('USERNAME_TAKEN', 'Username is already in use');
    }
  };

  function parse(body, { partial }) {
    const has = (key) => !partial || body[key] !== undefined;
    const fields = {};
    if (has('name')) fields.name = validate.text(body.name, 'name', { max: 80 });
    if (has('username')) fields.username = validate.text(body.username, 'username', { min: 3, max: 40 });
    if (has('phone')) fields.phone = body.phone ? validate.phone(body.phone).display : null;
    if (has('role')) fields.role = validate.oneOf(body.role, 'role', ROLES);
    if (body.active !== undefined) fields.active = validate.boolean(body.active, 'active') ? 1 : 0;
    return fields;
  }

  return {
    list: () => db.prepare(`SELECT ${COLUMNS} FROM users ORDER BY id`).all().map(toApi),

    get(actor, id) {
      if (actor.role !== 'admin' && actor.id !== id) throw forbidden();
      return toApi(find(id));
    },

    async create(actor, body) {
      const fields = parse(body, { partial: false });
      passwords.assertAcceptable(body.password, fields.username);
      assertUsernameFree(fields.username);
      const passwordHash = await passwords.hash(body.password);
      return db.transaction(() => {
        assertUsernameFree(fields.username);
        const { lastInsertRowid } = db
          .prepare(`INSERT INTO users (name, username, phone, role, active, password_hash, created_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?)`)
          .run(fields.name, fields.username, fields.phone, fields.role, fields.active ?? 1,
               passwordHash, clock().toISOString());
        audit(actor, 'create', 'user', lastInsertRowid, { role: fields.role });
        return toApi(find(lastInsertRowid));
      }).immediate();
    },

    async update(actor, id, body) {
      const fields = parse(body, { partial: true });
      const target = find(id);
      if (Object.keys(fields).length === 0 && body.password === undefined) {
        throw badRequest('Nothing to update');
      }

      // Setting a password asks for the administrator's own password again.
      if (body.password !== undefined) {
        const admin = db.prepare('SELECT password_hash FROM users WHERE id = ?').get(actor.id);
        if (!(await passwords.verify(body.current_admin_password ?? '', admin.password_hash))) {
          throw new AppError(403, 'WRONG_PASSWORD', 'Your current password is not correct');
        }
        passwords.assertAcceptable(body.password, fields.username ?? target.username);
        fields.password_hash = await passwords.hash(body.password);
      }

      return db.transaction(() => {
        const current = find(id);
        if (fields.username) assertUsernameFree(fields.username, id);
        const losesAdmin =
          current.role === 'admin' && current.active &&
          ((fields.role && fields.role !== 'admin') || fields.active === 0);
        if (losesAdmin) {
          const others = db
            .prepare("SELECT COUNT(*) AS n FROM users WHERE role = 'admin' AND active = 1 AND id <> ?")
            .get(id).n;
          if (others === 0) {
            throw conflict('LAST_ADMIN', 'At least one active administrator must remain');
          }
        }
        if (fields.active === 0 && id === actor.id) {
          throw conflict('SELF_DEACTIVATION', 'You cannot deactivate your own account');
        }

        const next = { ...fields, updated_at: clock().toISOString() };
        const names = Object.keys(next); // fixed names from parse(), never from the client
        db.prepare(`UPDATE users SET ${names.map((n) => `${n} = @${n}`).join(', ')} WHERE id = @id`)
          .run({ ...next, id });

        const mustSignInAgain = fields.password_hash || fields.active === 0 || (fields.role && fields.role !== current.role);
        if (mustSignInAgain) {
          db.prepare('DELETE FROM auth_sessions WHERE user_id = ? AND token_hash <> ?').run(id, actor.tokenHash ?? '');
        }
        audit(actor, 'update', 'user', id, {
          fields: Object.keys(fields).map((f) => (f === 'password_hash' ? 'password' : f)),
        });
        return toApi(find(id));
      }).immediate();
    },

    remove(actor, id) {
      db.transaction(() => {
        find(id);
        if (id === actor.id) throw conflict('SELF_DELETION', 'You cannot delete your own account');
        if (db.prepare('SELECT 1 FROM audit_log WHERE user_id = ? LIMIT 1').get(id)) {
          throw conflict('USER_HAS_HISTORY', 'This user has recorded activity. Deactivate the account instead');
        }
        db.prepare('DELETE FROM users WHERE id = ?').run(id);
        audit(actor, 'delete', 'user', id);
      }).immediate();
    },
  };
}

module.exports = { createUserService };

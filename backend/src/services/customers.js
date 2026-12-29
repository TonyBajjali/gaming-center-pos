const { badRequest, conflict, notFound } = require('../lib/errors');
const validate = require('../lib/validate');

const SELECT = `
  SELECT c.id, c.name, c.phone, c.notes, c.created_at, c.is_deleted, c.deleted_at,
         EXISTS (SELECT 1 FROM sessions s WHERE s.customer_id = c.id AND s.status = 'running') AS in_session
  FROM customers c`;
const toApi = (row) => ({ ...row, is_deleted: !!row.is_deleted, in_session: !!row.in_session });
const NOTES = { max: 1000 };

function createCustomerService({ db, clock, audit }) {
  const find = (id) => {
    const row = db.prepare(`${SELECT} WHERE c.id = ?`).get(id);
    if (!row) throw notFound('Customer');
    return toApi(row);
  };

  const assertPhoneFree = (digits, exceptId = 0) => {
    const taken = db
      .prepare('SELECT 1 FROM customers WHERE phone_digits = ? AND is_deleted = 0 AND id <> ?')
      .get(digits, exceptId);
    if (taken) throw conflict('PHONE_ALREADY_EXISTS', 'A customer with this phone number already exists');
  };

  return {
    get: find,

    list({ search }) {
      if (typeof search !== 'string' || !search.trim()) {
        return db.prepare(`${SELECT} WHERE c.is_deleted = 0 ORDER BY c.id`).all().map(toApi);
      }
      const term = validate.likePattern(search);
      return db
        .prepare(`${SELECT} WHERE c.is_deleted = 0
                  AND (c.name LIKE @term ESCAPE '\\' OR c.phone LIKE @term ESCAPE '\\' OR c.notes LIKE @term ESCAPE '\\')
                  ORDER BY c.id`)
        .all({ term })
        .map(toApi);
    },

    listDeleted: () =>
      db.prepare(`${SELECT} WHERE c.is_deleted = 1 ORDER BY c.deleted_at DESC, c.id DESC`).all().map(toApi),

    create(actor, body) {
      const name = validate.text(body.name, 'name', { max: 120 });
      const phone = validate.phone(body.phone);
      const notes = validate.optionalText(body.notes, 'notes', NOTES);
      return db.transaction(() => {
        assertPhoneFree(phone.digits);
        const { lastInsertRowid } = db
          .prepare(`INSERT INTO customers (name, phone, phone_digits, notes, created_at, created_by)
                    VALUES (?, ?, ?, ?, ?, ?)`)
          .run(name, phone.display, phone.digits, notes, clock().toISOString(), actor.id);
        return find(lastInsertRowid);
      }).immediate();
    },

    update(actor, id, body) {
      if (body.name === undefined && body.phone === undefined && body.notes === undefined) {
        throw badRequest('At least one of name, phone or notes is required');
      }
      const name = body.name === undefined ? undefined : validate.text(body.name, 'name', { max: 120 });
      const phone = body.phone === undefined ? undefined : validate.phone(body.phone);
      const notes = body.notes === undefined ? undefined : validate.optionalText(body.notes, 'notes', NOTES);
      return db.transaction(() => {
        const current = find(id);
        if (current.is_deleted) throw conflict('ALREADY_DELETED', 'A deleted customer cannot be edited');
        if (phone) assertPhoneFree(phone.digits, id);
        db.prepare(`UPDATE customers SET name = COALESCE(?, name), phone = COALESCE(?, phone),
                    phone_digits = COALESCE(?, phone_digits), notes = COALESCE(?, notes), updated_at = ? WHERE id = ?`)
          .run(name ?? null, phone?.display ?? null, phone?.digits ?? null, notes ?? null,
               clock().toISOString(), id);
        audit(actor, 'update', 'customer', id);
        return find(id);
      }).immediate();
    },

    /** Hides the customer everywhere but keeps the row, because past orders refer to it. */
    softDelete(actor, id) {
      return db.transaction(() => {
        const current = find(id);
        if (current.in_session) throw conflict('CUSTOMER_IN_SESSION', 'Stop the running sessions first');
        if (db.prepare("SELECT 1 FROM orders WHERE customer_id = ? AND status = 'open'").get(id)) {
          throw conflict('CUSTOMER_HAS_OPEN_ORDER', 'Check out or cancel the open order first');
        }
        if (!current.is_deleted) {
          db.prepare('UPDATE customers SET is_deleted = 1, deleted_at = ?, deleted_by = ? WHERE id = ?')
            .run(clock().toISOString(), actor.id, id);
          audit(actor, 'soft-delete', 'customer', id);
        }
        return { success: true, customer: find(id) };
      }).immediate();
    },

    /** Removes the row itself. Only possible for a customer without any history. */
    hardDelete(actor, id) {
      db.transaction(() => {
        find(id);
        const used = db
          .prepare(`SELECT EXISTS (SELECT 1 FROM sessions WHERE customer_id = @id)
                        OR EXISTS (SELECT 1 FROM orders WHERE customer_id = @id) AS used`)
          .get({ id }).used;
        if (used) throw conflict('CUSTOMER_HAS_HISTORY', 'This customer has sessions or orders');
        db.prepare('DELETE FROM customers WHERE id = ?').run(id);
        audit(actor, 'delete', 'customer', id);
      }).immediate();
    },
  };
}

module.exports = { createCustomerService };

const { badRequest, conflict, notFound } = require('../lib/errors');
const { toCents, fromCents } = require('../lib/money');
const validate = require('../lib/validate');

const SELECT = `
  SELECT p.id, p.name, p.device_label, p.hourly_price_cents, p.capacity, p.active,
         (SELECT COUNT(*) FROM sessions s WHERE s.platform_id = p.id AND s.status = 'running') AS running
  FROM platforms p`;

/** A PC seats one player. Console stations and VIP rooms seat up to four. */
const defaultCapacity = (name) => (/^pc(\s|$)/i.test(name.trim()) ? 1 : 4);

const toApi = (row) => ({
  id: row.id,
  name: row.name,
  device_label: row.device_label,
  hourly_price: fromCents(row.hourly_price_cents),
  capacity: row.capacity,
  active: !!row.active,
  active_sessions: row.running,
  // Derived from the running sessions, so it can never get out of step with them.
  in_session: row.running > 0,
  is_full: row.running >= row.capacity,
});

function createPlatformService({ db, audit }) {
  const find = (id) => {
    const row = db.prepare(`${SELECT} WHERE p.id = ?`).get(id);
    if (!row) throw notFound('Station');
    return row;
  };

  const assertLabelFree = (label, exceptId = 0) => {
    if (db.prepare('SELECT 1 FROM platforms WHERE device_label = ? AND active = 1 AND id <> ?').get(label, exceptId)) {
      throw conflict('DUPLICATE_DEVICE_LABEL', 'An active station with this label already exists');
    }
  };

  const price = (body) => toCents(body.hourly_price, 'hourly_price', { min: 1 });
  const capacity = (value) => validate.integer(value, 'capacity', { min: 1, max: 20 });

  function setPrice(actor, rows, cents) {
    const update = db.prepare('UPDATE platforms SET hourly_price_cents = ? WHERE id = ?');
    for (const row of rows) {
      update.run(cents, row.id);
      audit(actor, 'change-price', 'platform', row.id, {
        from: fromCents(row.hourly_price_cents),
        to: fromCents(cents),
      });
    }
  }

  return {
    get: (id) => toApi(find(id)),

    list({ search }) {
      if (typeof search !== 'string' || !search.trim()) {
        return db.prepare(`${SELECT} ORDER BY p.id`).all().map(toApi);
      }
      return db
        .prepare(`${SELECT} WHERE p.name LIKE @term ESCAPE '\\' OR p.device_label LIKE @term ESCAPE '\\' ORDER BY p.id`)
        .all({ term: validate.likePattern(search) })
        .map(toApi);
    },

    create(actor, body) {
      const name = validate.text(body.name, 'name', { max: 40 });
      const label = validate.text(body.device_label, 'device_label', { max: 60 });
      const cents = price(body);
      const seats = body.capacity === undefined ? defaultCapacity(name) : capacity(body.capacity);
      const active = body.active === undefined ? true : validate.boolean(body.active, 'active');
      return db.transaction(() => {
        if (active) assertLabelFree(label);
        const { lastInsertRowid } = db
          .prepare('INSERT INTO platforms (name, device_label, hourly_price_cents, capacity, active) VALUES (?, ?, ?, ?, ?)')
          .run(name, label, cents, seats, active ? 1 : 0);
        audit(actor, 'create', 'platform', lastInsertRowid);
        return toApi(find(lastInsertRowid));
      }).immediate();
    },

    update(actor, id, body) {
      const next = {};
      if (body.name !== undefined) next.name = validate.text(body.name, 'name', { max: 40 });
      if (body.device_label !== undefined) next.label = validate.text(body.device_label, 'device_label', { max: 60 });
      if (body.hourly_price !== undefined) next.cents = price(body);
      if (body.capacity !== undefined) next.capacity = capacity(body.capacity);
      if (body.active !== undefined) next.active = validate.boolean(body.active, 'active') ? 1 : 0;
      if (Object.keys(next).length === 0) throw badRequest('Nothing to update');

      return db.transaction(() => {
        const current = find(id);
        if (next.active === 0 && current.running > 0) {
          throw conflict('PLATFORM_BUSY', 'Stop the running sessions on this station first');
        }
        if (next.active ?? current.active) assertLabelFree(next.label ?? current.device_label, id);
        db.prepare(`UPDATE platforms SET name = ?, device_label = ?, capacity = ?, active = ? WHERE id = ?`)
          .run(next.name ?? current.name, next.label ?? current.device_label,
               next.capacity ?? current.capacity, next.active ?? current.active, id);
        if (next.cents !== undefined && next.cents !== current.hourly_price_cents) {
          setPrice(actor, [current], next.cents);
        }
        audit(actor, 'update', 'platform', id, { fields: Object.keys(next) });
        return toApi(find(id));
      }).immediate();
    },

    updatePrice(actor, id, body) {
      const cents = price(body);
      return db.transaction(() => {
        setPrice(actor, [find(id)], cents);
        return toApi(find(id));
      }).immediate();
    },

    /** Sets one price for every active station of a type, for example all PCs. */
    updatePriceByName(actor, name, body) {
      const cents = price(body);
      return db.transaction(() => {
        const rows = db.prepare(`${SELECT} WHERE LOWER(p.name) = LOWER(?) AND p.active = 1 ORDER BY p.id`).all(name);
        if (rows.length === 0) throw notFound('Station type');
        setPrice(actor, rows, cents);
        return {
          name,
          hourly_price: fromCents(cents),
          updatedCount: rows.length,
          platforms: rows.map((row) => toApi(find(row.id))),
        };
      }).immediate();
    },

    remove(actor, id) {
      db.transaction(() => {
        find(id);
        if (db.prepare('SELECT 1 FROM sessions WHERE platform_id = ? LIMIT 1').get(id)) {
          throw conflict('PLATFORM_HAS_SESSIONS', 'This station has sessions. Deactivate it instead');
        }
        db.prepare('DELETE FROM platforms WHERE id = ?').run(id);
        audit(actor, 'delete', 'platform', id);
      }).immediate();
    },
  };
}

module.exports = { createPlatformService };

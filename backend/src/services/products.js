const { badRequest, conflict, notFound } = require('../lib/errors');
const { toCents, fromCents } = require('../lib/money');
const validate = require('../lib/validate');

const CATEGORIES = ['drink', 'snack', 'other'];
const toApi = (row) => ({
  id: row.id,
  name: row.name,
  category: row.category,
  price: fromCents(row.price_cents),
  quantity: row.quantity,
  active: !!row.active,
});

function createProductService({ db, clock, audit }) {
  const find = (id) => {
    const row = db.prepare('SELECT * FROM products WHERE id = ?').get(id);
    if (!row) throw notFound('Product');
    return row;
  };

  const assertNameFree = (name, exceptId = 0) => {
    if (db.prepare('SELECT 1 FROM products WHERE name = ? AND active = 1 AND id <> ?').get(name, exceptId)) {
      throw conflict('DUPLICATE_PRODUCT', 'An active product with this name already exists');
    }
  };

  function parse(body) {
    const next = {};
    if (body.name !== undefined) next.name = validate.text(body.name, 'name', { max: 80 });
    if (body.price !== undefined) next.price_cents = toCents(body.price, 'price');
    if (body.category !== undefined) next.category = validate.oneOf(body.category, 'category', CATEGORIES);
    if (body.quantity !== undefined) {
      next.quantity = validate.integer(body.quantity, 'quantity', { min: 0, max: 1_000_000 });
    }
    if (body.active !== undefined) next.active = validate.boolean(body.active, 'active') ? 1 : 0;
    return next;
  }

  return {
    get: (id) => toApi(find(id)),

    /** Inactive products are included, because the history screen shows their names. */
    list({ search, category }) {
      if (category !== undefined) validate.oneOf(category, 'category', CATEGORIES);
      const term = typeof search === 'string' && search.trim() ? validate.likePattern(search) : null;
      return db
        .prepare(`SELECT * FROM products
                  WHERE (@term IS NULL OR name LIKE @term ESCAPE '\\') AND (@category IS NULL OR category = @category)
                  ORDER BY id`)
        .all({ term, category: category ?? null })
        .map(toApi);
    },

    create(actor, body) {
      if (body.name === undefined || body.price === undefined) throw badRequest('name and price are required');
      const next = { category: 'other', quantity: 0, active: 1, ...parse(body), now: clock().toISOString() };
      return db.transaction(() => {
        if (next.active) assertNameFree(next.name);
        const { lastInsertRowid } = db
          .prepare(`INSERT INTO products (name, category, price_cents, quantity, active, created_at, updated_at)
                    VALUES (@name, @category, @price_cents, @quantity, @active, @now, @now)`)
          .run(next);
        audit(actor, 'create', 'product', lastInsertRowid);
        return toApi(find(lastInsertRowid));
      }).immediate();
    },

    update(actor, id, body) {
      const changes = parse(body);
      if (Object.keys(changes).length === 0) throw badRequest('Nothing to update');
      return db.transaction(() => {
        const current = find(id);
        const next = { ...current, ...changes, updated_at: clock().toISOString() };
        if (changes.active === 0) {
          const inUse = db
            .prepare(`SELECT 1 FROM order_items i JOIN orders o ON o.id = i.order_id
                      WHERE i.product_id = ? AND o.status = 'open' LIMIT 1`)
            .get(id);
          if (inUse) throw conflict('PRODUCT_IN_USE', 'This product is in an open order');
        }
        if (next.active) assertNameFree(next.name, id);
        db.prepare(`UPDATE products SET name = @name, category = @category, price_cents = @price_cents,
                    quantity = @quantity, active = @active, updated_at = @updated_at WHERE id = @id`).run(next);
        audit(actor, 'update', 'product', id, { changes });
        return toApi(find(id));
      }).immediate();
    },

    remove(actor, id) {
      db.transaction(() => {
        find(id);
        if (db.prepare('SELECT 1 FROM order_items WHERE product_id = ? LIMIT 1').get(id)) {
          throw conflict('PRODUCT_IN_USE', 'This product was sold before. Deactivate it instead');
        }
        db.prepare('DELETE FROM products WHERE id = ?').run(id);
        audit(actor, 'delete', 'product', id);
      }).immediate();
    },
  };
}

module.exports = { createProductService };

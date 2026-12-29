const { badRequest, conflict, notFound } = require('../lib/errors');
const { toCents, fromCents } = require('../lib/money');
const { orderTotalCents } = require('../lib/pricing');
const validate = require('../lib/validate');

const STATUSES = ['open', 'paid', 'completed', 'cancelled'];
const PAYMENT_METHODS = ['cash', 'card'];
const UNDO_WINDOW_MS = 20 * 60_000;
const MAX_QUANTITY = 1000;

const ITEM_SELECT = `
  SELECT i.*, pr.name AS product_name, pr.category AS product_category,
         s.start_time, s.end_time, s.total_minutes, s.price_per_hour_cents, s.platform_id,
         pl.name AS platform_name, pl.device_label AS platform_label
  FROM order_items i
  LEFT JOIN products  pr ON pr.id = i.product_id
  LEFT JOIN sessions  s  ON s.id = i.session_id
  LEFT JOIN platforms pl ON pl.id = s.platform_id`;

const orderToApi = (row) => ({
  id: row.id,
  customer_id: row.customer_id,
  status: row.status,
  subtotal: fromCents(row.subtotal_cents),
  discount: fromCents(row.discount_cents),
  total_amount: fromCents(row.total_cents),
  created_at: row.created_at,
  updated_at: row.updated_at,
  closed_at: row.closed_at,
  payment_method: row.payment_method,
  note: row.note,
});

function itemToApi(row) {
  const item = {
    id: row.id,
    order_id: row.order_id,
    item_type: row.item_type,
    session_id: row.session_id,
    product_id: row.product_id,
    quantity: row.quantity,
    unit_price: fromCents(row.unit_price_cents),
    line_total: fromCents(row.line_total_cents),
    created_at: row.created_at,
    session: null,
    product: null,
  };
  if (row.item_type === 'product') {
    item.product = { id: row.product_id, name: row.product_name, category: row.product_category };
    return item;
  }
  item.platform_name = row.platform_name;
  item.platform_label = row.platform_label;
  item.total_minutes = row.total_minutes;
  item.session = {
    id: row.session_id,
    platform_id: row.platform_id,
    start_time: row.start_time,
    end_time: row.end_time,
    total_minutes: row.total_minutes,
    price_per_hour: fromCents(row.price_per_hour_cents),
    total_price: fromCents(row.line_total_cents),
  };
  return item;
}

function createOrderService({ db, clock, audit, cash }) {
  const inTransaction = (fn) => db.transaction(fn).immediate();

  const find = (id) => {
    const row = db.prepare('SELECT * FROM orders WHERE id = ?').get(id);
    if (!row) throw notFound('Order');
    return row;
  };
  const findOpen = (id) => {
    const row = find(id);
    if (row.status !== 'open') throw conflict('INVALID_STATE', 'Only open orders can be changed');
    return row;
  };
  const itemsOf = (orderId) =>
    db.prepare(`${ITEM_SELECT} WHERE i.order_id = ? ORDER BY i.id`).all(orderId).map(itemToApi);
  const isPlaying = (customerId) =>
    !!db.prepare("SELECT 1 FROM sessions WHERE customer_id = ? AND status = 'running' LIMIT 1").get(customerId);

  /** The one place where order totals are computed. */
  function recompute(orderId) {
    const order = find(orderId);
    const subtotal = db
      .prepare('SELECT COALESCE(SUM(line_total_cents), 0) AS cents FROM order_items WHERE order_id = ?')
      .get(orderId).cents;
    db.prepare('UPDATE orders SET subtotal_cents = ?, total_cents = ?, updated_at = ? WHERE id = ?')
      .run(subtotal, orderTotalCents(subtotal, order.discount_cents), clock().toISOString(), orderId);
    return find(orderId);
  }

  function takeFromStock(productId, quantity) {
    const { changes } = db
      .prepare('UPDATE products SET quantity = quantity - @quantity WHERE id = @productId AND quantity >= @quantity')
      .run({ productId, quantity });
    if (changes === 0) {
      const available = db.prepare('SELECT quantity FROM products WHERE id = ?').get(productId).quantity;
      throw conflict('INSUFFICIENT_STOCK', `Only ${available} left in stock`, { available });
    }
  }
  const returnToStock = (productId, quantity) =>
    db.prepare('UPDATE products SET quantity = quantity + ? WHERE id = ?').run(quantity, productId);
  function returnAllToStock(orderId) {
    const lines = db
      .prepare("SELECT product_id, quantity FROM order_items WHERE order_id = ? AND item_type = 'product'")
      .all(orderId);
    for (const line of lines) returnToStock(line.product_id, line.quantity);
  }

  function insertItem(orderId, { type, sessionId = null, productId = null, quantity = 1, unitCents }) {
    return db
      .prepare(`INSERT INTO order_items
                (order_id, item_type, session_id, product_id, quantity, unit_price_cents, line_total_cents, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)`)
      .run(orderId, type, sessionId, productId, quantity, unitCents, unitCents * quantity, clock().toISOString())
      .lastInsertRowid;
  }

  const setLineQuantity = db.prepare(
    'UPDATE order_items SET quantity = @quantity, line_total_cents = @quantity * unit_price_cents WHERE id = @id');

  /** Adds units of a product. Units with the same price share a line. */
  function addUnits(orderId, productId, quantity) {
    const product = db.prepare('SELECT * FROM products WHERE id = ?').get(productId);
    if (!product) throw notFound('Product');
    if (!product.active) throw conflict('PRODUCT_INACTIVE', 'This product is not for sale');
    takeFromStock(productId, quantity);
    const line = db
      .prepare('SELECT id, quantity FROM order_items WHERE order_id = ? AND product_id = ? AND unit_price_cents = ?')
      .get(orderId, productId, product.price_cents);
    if (line) {
      setLineQuantity.run({ id: line.id, quantity: line.quantity + quantity });
      return line.id;
    }
    return insertItem(orderId, { type: 'product', productId, quantity, unitCents: product.price_cents });
  }

  /** Takes units off, newest line first, and puts them back on the shelf. */
  function removeUnits(orderId, productId, quantity) {
    const lines = db
      .prepare('SELECT id, quantity FROM order_items WHERE order_id = ? AND product_id = ? ORDER BY id DESC')
      .all(orderId, productId);
    const onOrder = lines.reduce((sum, line) => sum + line.quantity, 0);
    if (onOrder < quantity) throw conflict('NO_ITEM', 'The order does not contain that many units');
    let left = quantity;
    for (const line of lines) {
      const taken = Math.min(left, line.quantity);
      if (taken === line.quantity) db.prepare('DELETE FROM order_items WHERE id = ?').run(line.id);
      else setLineQuantity.run({ id: line.id, quantity: line.quantity - taken });
      left -= taken;
      if (left === 0) break;
    }
    returnToStock(productId, quantity);
  }

  function setDiscount(actor, order, cents) {
    if (cents > order.subtotal_cents) {
      throw badRequest('The discount cannot be higher than the order subtotal', 'DISCOUNT_TOO_LARGE');
    }
    if (cents === order.discount_cents) return order;
    db.prepare('UPDATE orders SET discount_cents = ? WHERE id = ?').run(cents, order.id);
    audit(actor, 'discount', 'order', order.id, {
      from: fromCents(order.discount_cents),
      to: fromCents(cents),
    });
    return recompute(order.id);
  }

  function cancel(actor, order) {
    if (isPlaying(order.customer_id)) {
      throw conflict('CUSTOMER_IN_SESSION', 'Stop the running sessions of this customer first');
    }
    returnAllToStock(order.id);
    const now = clock().toISOString();
    db.prepare("UPDATE orders SET status = 'cancelled', closed_at = ?, closed_by = ?, updated_at = ? WHERE id = ?")
      .run(now, actor.id, now, order.id);
    audit(actor, 'cancel', 'order', order.id, { total: fromCents(order.total_cents) });
  }

  function details(orders) {
    if (orders.length === 0) return [];
    const itemsByOrder = new Map(orders.map((order) => [order.id, []]));
    for (const row of db.prepare(`${ITEM_SELECT} ORDER BY i.id`).iterate()) {
      itemsByOrder.get(row.order_id)?.push(itemToApi(row));
    }
    const customers = new Map(
      db.prepare('SELECT id, name, phone, created_at FROM customers').all().map((c) => [c.id, c]));
    return orders.map((order) => ({
      order: orderToApi(order),
      customer: customers.get(order.customer_id) ?? null,
      items: itemsByOrder.get(order.id),
    }));
  }

  return {
    get(id) {
      const order = find(id);
      const customer = db
        .prepare('SELECT id, name, phone, created_at FROM customers WHERE id = ?')
        .get(order.customer_id);
      return { order: orderToApi(order), customer, items: itemsOf(id) };
    },

    items(id) {
      find(id);
      return itemsOf(id);
    },

    /** With include=details, orders come with customer and items, in a fixed number of queries. */
    list({ status, customer_id: customerId, include }) {
      if (status !== undefined) validate.oneOf(status, 'status', STATUSES);
      const rows = db
        .prepare(`SELECT * FROM orders WHERE (@status IS NULL OR status = @status)
                  AND (@customerId IS NULL OR customer_id = @customerId) ORDER BY id`)
        .all({
          status: status ?? null,
          customerId: customerId === undefined ? null : validate.id(customerId, 'customer_id'),
        });
      return include === 'details' ? details(rows) : rows.map(orderToApi);
    },

    /** The customer's open order, opened now if there is none. */
    ensureOpen(actor, customerId) {
      const existing = db.prepare("SELECT * FROM orders WHERE customer_id = ? AND status = 'open'").get(customerId);
      return existing ? orderToApi(existing) : this.open(actor, { customer_id: customerId });
    },

    open(actor, body) {
      const customerId = validate.id(body.customer_id, 'customer_id');
      return inTransaction(() => {
        if (!db.prepare('SELECT 1 FROM customers WHERE id = ? AND is_deleted = 0').get(customerId)) {
          throw notFound('Customer');
        }
        const existing = db.prepare("SELECT id FROM orders WHERE customer_id = ? AND status = 'open'").get(customerId);
        if (existing) {
          throw conflict('ORDER_ALREADY_OPEN', 'This customer already has an open order', { order_id: existing.id });
        }
        const now = clock().toISOString();
        const { lastInsertRowid } = db
          .prepare('INSERT INTO orders (customer_id, created_at, updated_at, created_by) VALUES (?, ?, ?, ?)')
          .run(customerId, now, now, actor.id);
        return orderToApi(find(lastInsertRowid));
      });
    },

    addSession(actor, orderId, body) {
      const sessionId = validate.id(body.session_id, 'session_id');
      return inTransaction(() => {
        const order = findOpen(orderId);
        const session = db.prepare('SELECT * FROM sessions WHERE id = ?').get(sessionId);
        if (!session) throw notFound('Session');
        if (session.status !== 'finished') {
          throw conflict('INVALID_SESSION_STATE', 'Stop the session before adding it to an order');
        }
        if (session.customer_id !== order.customer_id) {
          throw conflict('WRONG_CUSTOMER', 'This session belongs to another customer');
        }
        if (db.prepare('SELECT 1 FROM order_items WHERE session_id = ?').get(sessionId)) {
          throw conflict('SESSION_ALREADY_ADDED', 'This session is already on an order');
        }
        insertItem(orderId, { type: 'session', sessionId, unitCents: session.total_price_cents });
        const updated = recompute(orderId);
        return { order: orderToApi(updated), item: itemsOf(orderId).at(-1) };
      });
    },

    /** Takes a session off the bill. The session itself stays in the history. */
    removeSession(actor, orderId, sessionId) {
      return inTransaction(() => {
        findOpen(orderId);
        const { changes } = db
          .prepare('DELETE FROM order_items WHERE order_id = ? AND session_id = ?')
          .run(orderId, sessionId);
        if (changes === 0) throw notFound('Session line');
        audit(actor, 'waive-session', 'order', orderId, { session_id: sessionId });
        const order = recompute(orderId);
        return { success: true, order_id: orderId, session_id: sessionId, total_amount: fromCents(order.total_cents) };
      });
    },

    addProduct(actor, orderId, body) {
      const productId = validate.id(body.product_id, 'product_id');
      const quantity = body.quantity === undefined
        ? 1
        : validate.integer(body.quantity, 'quantity', { min: 1, max: MAX_QUANTITY });
      return inTransaction(() => {
        findOpen(orderId);
        const itemId = addUnits(orderId, productId, quantity);
        const order = recompute(orderId);
        return { order: orderToApi(order), item: itemsOf(orderId).find((item) => item.id === itemId) };
      });
    },

    changeProductQuantity(actor, orderId, body) {
      const productId = validate.id(body.product_id, 'product_id');
      const delta = validate.integer(body.delta, 'delta', { min: -MAX_QUANTITY, max: MAX_QUANTITY });
      if (delta === 0) throw badRequest('delta cannot be zero');
      return inTransaction(() => {
        findOpen(orderId);
        if (delta > 0) addUnits(orderId, productId, delta);
        else removeUnits(orderId, productId, -delta);
        const order = recompute(orderId);
        const quantity = db
          .prepare('SELECT COALESCE(SUM(quantity), 0) AS n FROM order_items WHERE order_id = ? AND product_id = ?')
          .get(orderId, productId).n;
        return { success: true, order: orderToApi(order), product_id: productId, quantity };
      });
    },

    /** Changes discount or note, or cancels. Paying is only possible through checkout. */
    update(actor, orderId, body) {
      const discount = body.discount ?? body.discount_amount;
      if (body.total_amount !== undefined) throw badRequest('total_amount is computed by the server');
      if (body.status !== undefined && body.status !== 'cancelled') {
        throw badRequest('status can only be set to cancelled. Use checkout, undo-checkout or complete');
      }
      if (discount === undefined && body.note === undefined && body.status === undefined) {
        throw badRequest('Provide discount, note or status');
      }
      const discountCents = discount === undefined ? undefined : toCents(discount, 'discount');
      const note = body.note === undefined ? undefined : validate.optionalText(body.note, 'note', { max: 500 });
      return inTransaction(() => {
        const order = findOpen(orderId);
        if (discountCents !== undefined) setDiscount(actor, order, discountCents);
        if (note !== undefined) {
          db.prepare('UPDATE orders SET note = ?, updated_at = ? WHERE id = ?')
            .run(note || null, clock().toISOString(), orderId);
        }
        if (body.status === 'cancelled') cancel(actor, find(orderId));
        return orderToApi(find(orderId));
      });
    },

    /** Everything below happens together or not at all. */
    checkout(actor, orderId, body) {
      const method = validate.oneOf(body.payment_method ?? 'cash', 'payment_method', PAYMENT_METHODS);
      const discount = body.discount_amount ?? body.discount;
      const discountCents = discount === undefined ? undefined : toCents(discount, 'discount_amount');
      const givenCents = method === 'cash' ? toCents(body.amount_given, 'amount_given') : null;

      return inTransaction(() => {
        let order = findOpen(orderId);
        if (isPlaying(order.customer_id)) {
          throw conflict('CUSTOMER_IN_SESSION', 'Stop the running sessions of this customer first');
        }
        const items = itemsOf(orderId);
        if (items.length === 0) throw conflict('EMPTY_ORDER', 'An empty order cannot be checked out');

        order = recompute(orderId);
        // An older discount can exceed the subtotal after lines were removed: store what really applied.
        order = setDiscount(actor, order, discountCents ?? Math.min(order.discount_cents, order.subtotal_cents));
        const total = order.total_cents;
        if (method === 'cash' && givenCents < total) {
          throw badRequest('amount_given is less than the order total', 'INSUFFICIENT_PAYMENT');
        }

        const now = clock().toISOString();
        const receiptId = db
          .prepare(`INSERT INTO receipts (order_id, subtotal_cents, discount_cents, total_cents, payment_method, created_at, created_by)
                    VALUES (?, ?, ?, ?, ?, ?, ?)`)
          .run(orderId, order.subtotal_cents, order.discount_cents, total, method, now, actor.id).lastInsertRowid;
        const cashPayment = method === 'cash'
          ? cash.recordSale({ receiptId, orderId, amountCents: total, givenCents, now })
          : null;
        db.prepare(`UPDATE orders SET status = 'paid', closed_at = ?, closed_by = ?, payment_method = ?, updated_at = ?
                    WHERE id = ?`).run(now, actor.id, method, now, orderId);
        audit(actor, 'checkout', 'order', orderId, { total: fromCents(total), method });

        return {
          order: orderToApi(find(orderId)),
          items,
          receipt_id: receiptId,
          cash_payment: cashPayment,
          totals: {
            subtotal: fromCents(order.subtotal_cents),
            discount: fromCents(order.discount_cents),
            total: fromCents(total),
          },
        };
      });
    },

    /** Reopens an order within 20 minutes. Payment records are voided, never deleted. */
    undoCheckout(actor, orderId) {
      return inTransaction(() => {
        const order = find(orderId);
        if (order.status !== 'paid' && order.status !== 'completed') {
          throw conflict('ORDER_NOT_PAID', 'This order is not paid');
        }
        const now = clock();
        if (now - new Date(order.closed_at) > UNDO_WINDOW_MS) {
          throw conflict('UNDO_EXPIRED', 'A payment can only be undone within 20 minutes');
        }
        if (db.prepare("SELECT 1 FROM orders WHERE customer_id = ? AND status = 'open'").get(order.customer_id)) {
          throw conflict('ORDER_ALREADY_OPEN', 'This customer already has another open order');
        }
        if (!db.prepare('SELECT 1 FROM customers WHERE id = ? AND is_deleted = 0').get(order.customer_id)) {
          throw conflict('CUSTOMER_DELETED', 'This customer was deleted');
        }
        const receipt = db.prepare('SELECT id FROM receipts WHERE order_id = ? AND voided_at IS NULL').get(orderId);
        cash.voidSale(receipt.id, now.toISOString());
        db.prepare('UPDATE receipts SET voided_at = ?, voided_by = ? WHERE id = ?')
          .run(now.toISOString(), actor.id, receipt.id);
        db.prepare(`UPDATE orders SET status = 'open', closed_at = NULL, closed_by = NULL, payment_method = NULL WHERE id = ?`)
          .run(orderId);
        audit(actor, 'undo-checkout', 'order', orderId, { total: fromCents(order.total_cents) });
        return { order: orderToApi(recompute(orderId)) };
      });
    },

    complete(actor, orderId) {
      return inTransaction(() => {
        if (find(orderId).status !== 'paid') {
          throw conflict('INVALID_STATE', 'Only paid orders can be completed');
        }
        db.prepare("UPDATE orders SET status = 'completed', updated_at = ? WHERE id = ?")
          .run(clock().toISOString(), orderId);
        audit(actor, 'complete', 'order', orderId);
        return orderToApi(find(orderId));
      });
    },

    /** Paid orders are accounting records and stay. */
    remove(actor, orderId) {
      inTransaction(() => {
        const order = find(orderId);
        if (db.prepare('SELECT 1 FROM receipts WHERE order_id = ? LIMIT 1').get(orderId)) {
          throw conflict('ORDER_HAS_PAYMENTS', 'An order that was paid cannot be deleted');
        }
        if (order.status === 'open') returnAllToStock(orderId);
        db.prepare('DELETE FROM orders WHERE id = ?').run(orderId);
        audit(actor, 'delete', 'order', orderId, { status: order.status, total: fromCents(order.total_cents) });
      });
    },
  };
}

module.exports = { createOrderService, UNDO_WINDOW_MS };

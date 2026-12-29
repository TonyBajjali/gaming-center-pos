/** Records who did what. Call it inside the same transaction as the change. */
function createAudit({ db, clock }) {
  const insert = db.prepare(`
    INSERT INTO audit_log (created_at, user_id, action, entity, entity_id, details)
    VALUES (?, ?, ?, ?, ?, ?)`);
  return (actor, action, entity, entityId, details) =>
    insert.run(
      clock().toISOString(),
      actor?.id ?? null,
      action,
      entity,
      entityId ?? null,
      details ? JSON.stringify(details) : null
    );
}

module.exports = { createAudit };

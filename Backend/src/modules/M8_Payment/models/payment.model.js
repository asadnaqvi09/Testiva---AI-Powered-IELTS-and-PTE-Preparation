import crypto from "node:crypto";
import pool from "../../../config/db.js";

export const generateReferenceId = () => `TST-${crypto.randomBytes(5).toString("hex").toUpperCase()}`;

/* ---------- checkout attempts ---------- */
export const createCheckoutRow = async ({ userId, plan, amount, currency = "PKR" }) => {
  const { rows } = await pool.query(
    `INSERT INTO payment_checkouts (user_id, plan, amount, currency, provider)
     VALUES ($1,$2,$3,$4,'safepay') RETURNING *`,
    [userId, plan, amount, currency],
  );
  return rows[0];
};

export const setCheckoutTracker = async (id, tracker) => {
  const { rows } = await pool.query(
    `UPDATE payment_checkouts SET provider_tracker = $2, updated_at = NOW() WHERE id = $1 RETURNING *`,
    [id, tracker],
  );
  return rows[0] || null;
};

export const findCheckoutByRef = async ({ tracker, orderId }) => {
  const { rows } = await pool.query(
    `SELECT * FROM payment_checkouts WHERE ($1::text IS NOT NULL AND provider_tracker = $1)
        OR ($2::uuid IS NOT NULL AND id = $2) LIMIT 1`,
    [tracker || null, orderId || null],
  );
  return rows[0] || null;
};

export const markCheckoutFailed = async (tracker) => {
  await pool.query(
    `UPDATE payment_checkouts SET status = 'failed', updated_at = NOW()
     WHERE provider_tracker = $1 AND status = 'pending'`,
    [tracker],
  );
};

/* ---------- webhook audit ---------- */
export const recordWebhookEvent = async ({ eventToken, eventType }) => {
  if (!eventToken) return null;
  const { rows } = await pool.query(
    `INSERT INTO payment_webhook_events (provider, event_token, event_type)
     VALUES ('safepay',$1,$2) ON CONFLICT (provider, event_token) DO NOTHING RETURNING id`,
    [eventToken, eventType || null],
  );
  return rows[0] || null;
};

/* ---------- ledger reads ---------- */
export const findPaymentByTracker = async (tracker) => {
  const { rows } = await pool.query(
    `SELECT * FROM payment_events WHERE provider_tracker = $1 LIMIT 1`,
    [tracker],
  );
  return rows[0] || null;
};

export const findPaymentById = async (id) => {
  const { rows } = await pool.query(`SELECT * FROM payment_events WHERE id = $1`, [id]);
  return rows[0] || null;
};

/** L6 - paginated ledger (admin + student invoices). Legacy Stripe rows stay readable. */
export const listPaymentEventsPaginated = async ({ limit = 20, offset = 0, userId = null, plan = null }) => {
  const conditions = [];
  const params = [];
  let i = 1;
  if (userId) { conditions.push(`pe.user_id = $${i++}::uuid`); params.push(userId); }
  if (plan) { conditions.push(`pe.plan = $${i++}`); params.push(plan); }
  const where = conditions.length ? `WHERE ${conditions.join(" AND ")}` : "";
  const limitIdx = i;
  const offsetIdx = i + 1;
  const [rows, countRow] = await Promise.all([
    pool.query(
      `SELECT pe.id, pe.user_id, pe.stripe_session_id, pe.stripe_payment_intent,
              pe.provider, pe.provider_tracker, pe.reference_id,
              pe.plan, pe.unlocked_exam, pe.subscription, pe.amount_total,
              pe.currency, pe.status, pe.created_at,
              pe.refunded_amount, pe.refund_type, pe.refunded_at, pe.refund_reason,
              u.full_name, u.email
       FROM payment_events pe
       LEFT JOIN users u ON u.id = pe.user_id
       ${where}
       ORDER BY pe.created_at DESC
       LIMIT $${limitIdx} OFFSET $${offsetIdx}`,
      [...params, limit, offset],
    ),
    pool.query(`SELECT COUNT(*)::INT AS total FROM payment_events pe ${where}`, params),
  ]);
  return { items: rows.rows, total: countRow.rows[0]?.total || 0 };
};

export const listPaymentEventsForUser = async (userId, { limit = 20, offset = 0 } = {}) =>
  listPaymentEventsPaginated({ limit, offset, userId });

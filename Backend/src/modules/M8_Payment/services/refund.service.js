import pool from "../../../config/db.js";
import { computeRefund } from "./refundPolicy.js";
import { recalcEntitlement } from "./entitlement.js";
import { refundTracker } from "./safepay.service.js";
import { formatPkr } from "./planCatalog.js";

const fail = (status, message, code) => Object.assign(new Error(message), { status, code });

const REFUND_REASONS = {
  already_refunded_or_not_completed: "This payment is already refunded or not completed",
  outside_refund_window: "Outside the automatic refund window (handle manually)",
  invalid_date: "Invalid payment date",
};

/** Data for the admin refund modal checklist. */
export const previewRefund = async (paymentId) => {
  const { rows } = await pool.query(
    `SELECT pe.*, u.full_name, u.email, u.subscription AS user_subscription, u.unlocked_exam AS user_unlocked_exam
     FROM payment_events pe LEFT JOIN users u ON u.id = pe.user_id WHERE pe.id = $1`,
    [paymentId],
  );
  const p = rows[0];
  if (!p) throw fail(404, "Payment not found", "not_found");
  const r = computeRefund(p);
  return {
    payment_id: p.id,
    reference_id: p.reference_id,
    user: { id: p.user_id, full_name: p.full_name, email: p.email },
    plan: p.plan,
    provider: p.provider || (p.stripe_session_id ? "stripe" : null),
    status: p.status,
    amount_total: p.amount_total,
    amount_label: formatPkr(p.amount_total || 0),
    currency: p.currency,
    paid_at: p.created_at,
    days_elapsed: r.days,
    refundable_online: p.provider === "safepay" && Boolean(p.provider_tracker),
    eligible: r.eligible && p.provider === "safepay" && Boolean(p.provider_tracker),
    refund_type: r.type,
    refund_amount: r.amount,
    refund_amount_label: formatPkr(r.amount),
    access_effect: r.type === "full" ? "Access will be recalculated (may revert to Free)" : r.type === "half" ? "Access is kept" : null,
    blocked_reason: r.eligible ? (p.provider === "safepay" ? null : "Legacy payment: refund manually") : REFUND_REASONS[r.reason] || r.reason,
  };
};

/**
 * Finalize a refund in one transaction. Idempotent: webhook and admin flow can both call it.
 * type/amount come from the caller; recalculates access only on a full refund.
 */
export const finalizeRefund = async ({ paymentId, tracker, type, amount, reason = null, adminId = null }) => {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const { rows } = await client.query(
      paymentId
        ? `SELECT * FROM payment_events WHERE id = $1 FOR UPDATE`
        : `SELECT * FROM payment_events WHERE provider_tracker = $1 FOR UPDATE`,
      [paymentId || tracker],
    );
    const p = rows[0];
    if (!p) throw fail(404, "Payment not found", "not_found");
    if (p.status === "refunded" || p.status === "partially_refunded") {
      await client.query("COMMIT");
      return { alreadyProcessed: true, payment: p };
    }

    const refundType = type || p.refund_type || "full";
    const refundAmount = Number.isInteger(amount) && amount > 0 ? amount : refundType === "full" ? p.amount_total : Math.floor(p.amount_total / 2);
    const newStatus = refundType === "full" ? "refunded" : "partially_refunded";

    const { rows: upd } = await client.query(
      `UPDATE payment_events
       SET status = $2, refunded_amount = $3, refund_type = $4, refunded_at = NOW(),
           refund_reason = COALESCE($5, refund_reason), refunded_by = COALESCE($6, refunded_by)
       WHERE id = $1 RETURNING *`,
      [p.id, newStatus, refundAmount, refundType, reason, adminId],
    );

    let entitlement = null;
    if (refundType === "full" && p.user_id) {
      const { rows: rest } = await client.query(
        `SELECT subscription, unlocked_exam FROM payment_events
         WHERE user_id = $1 AND id <> $2 AND status IN ('completed','partially_refunded')`,
        [p.user_id, p.id],
      );
      entitlement = recalcEntitlement(rest);
      await client.query(
        `UPDATE users SET subscription = $2, unlocked_exam = $3, updated_at = NOW() WHERE id = $1`,
        [p.user_id, entitlement.subscription, entitlement.unlocked_exam],
      );
    }

    if (adminId) {
      await client.query(
        `INSERT INTO admin_logs (admin_id, action, target_user_id, details, created_at) VALUES ($1,$2,$3,$4,NOW())`,
        [adminId, "Payment Refund", p.user_id, JSON.stringify({
          payment_id: p.id, reference_id: p.reference_id, refund_type: refundType, refund_amount: refundAmount, reason, access_after: entitlement,
        })],
      );
    }
    await client.query("COMMIT");
    return { alreadyProcessed: false, payment: upd[0], entitlement };
  } catch (err) {
    await client.query("ROLLBACK").catch(() => {});
    throw err;
  } finally {
    client.release();
  }
};

/** Admin-initiated refund: lock -> call Safepay -> finalize. */
export const refundPayment = async ({ paymentId, adminId, reason }) => {
  const client = await pool.connect();
  let payment;
  let decision;
  try {
    await client.query("BEGIN");
    const { rows } = await client.query(`SELECT * FROM payment_events WHERE id = $1 FOR UPDATE`, [paymentId]);
    payment = rows[0];
    if (!payment) throw fail(404, "Payment not found", "not_found");
    if (payment.provider !== "safepay" || !payment.provider_tracker) {
      throw fail(400, "Legacy payment: refund it manually", "legacy_payment");
    }
    decision = computeRefund(payment);
    if (!decision.eligible) throw fail(409, REFUND_REASONS[decision.reason] || "Not refundable", decision.reason);
    await client.query(
      `UPDATE payment_events SET status = 'refunding', refund_type = $2, refund_reason = $3 WHERE id = $1`,
      [payment.id, decision.type, reason || null],
    );
    await client.query("COMMIT");
  } catch (err) {
    await client.query("ROLLBACK").catch(() => {});
    throw err;
  } finally {
    client.release();
  }

  try {
    await refundTracker(payment.provider_tracker, { amount: decision.amount, reason });
  } catch (err) {
    await pool.query(`UPDATE payment_events SET status = 'completed', refund_type = NULL WHERE id = $1 AND status = 'refunding'`, [payment.id]);
    console.error("refundPayment: Safepay refund failed:", err.message);
    throw fail(502, "Safepay refund failed. Nothing was changed.", "provider_error");
  }

  return finalizeRefund({ paymentId: payment.id, type: decision.type, amount: decision.amount, reason, adminId });
};

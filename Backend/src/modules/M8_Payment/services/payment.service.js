import pool from "../../../config/db.js";
import { getPlan, priceForUser } from "./planCatalog.js";
import { mergeEntitlement, planAddsAccess } from "./entitlement.js";
import { createHostedCheckout } from "./safepay.service.js";
import {
  createCheckoutRow,
  setCheckoutTracker,
  generateReferenceId,
} from "../models/payment.model.js";

const USER_RETURNING = `id, email, full_name, role, subscription, preference, unlocked_exam`;

/** Server decides amount from the catalog; the client only sends a plan key. */
export const startCheckout = async ({ user, planKey, redirectUrl, cancelUrl }) => {
  const plan = getPlan(planKey);
  if (!plan) throw Object.assign(new Error("Invalid plan"), { status: 400 });

  // Jo access pehle se hai wo dobara khareedne se rokna (purani APK se bhi paisa nahi katega)
  if (!planAddsAccess(user, plan)) {
    throw Object.assign(new Error("You already have access to this exam. No payment needed."), { status: 409 });
  }

  // Qeemat user ke hisaab se (Basic ke baad Premium = sirf farq); server hi tay karta hai
  const price = priceForUser(user, plan);
  const row = await createCheckoutRow({ userId: user.id, plan: plan.key, amount: price.amount, currency: plan.currency });
  const { tracker, checkoutUrl } = await createHostedCheckout({
    amount: price.amount,
    orderId: row.id,
    redirectUrl: `${redirectUrl}${redirectUrl.includes("?") ? "&" : "?"}order_id=${row.id}`,
    cancelUrl,
  });
  await setCheckoutTracker(row.id, tracker);
  return { orderId: row.id, tracker, checkoutUrl, plan, amount: price.amount, isUpgrade: price.is_upgrade };
};

/**
 * Idempotent fulfillment: one transaction, row-locked on the checkout.
 * Safe to call from both the webhook and /confirm, in any order, any number of times.
 */
export const fulfillCheckout = async ({ tracker, rawPayload = {} }) => {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const { rows: co } = await client.query(
      `SELECT * FROM payment_checkouts WHERE provider_tracker = $1 FOR UPDATE`,
      [tracker],
    );
    const checkout = co[0];
    if (!checkout) throw Object.assign(new Error("Unknown tracker"), { status: 404 });

    if (checkout.status === "completed") {
      const { rows: u } = await client.query(`SELECT ${USER_RETURNING} FROM users WHERE id = $1`, [checkout.user_id]);
      await client.query("COMMIT");
      return { alreadyProcessed: true, user: u[0] || null, checkout };
    }

    const plan = getPlan(checkout.plan);
    if (!plan) throw new Error(`Checkout has unknown plan: ${checkout.plan}`);

    const { rows: cu } = await client.query(
      `SELECT subscription, unlocked_exam FROM users WHERE id = $1 FOR UPDATE`,
      [checkout.user_id],
    );
    if (!cu[0]) throw Object.assign(new Error("User not found"), { status: 404 });
    const next = mergeEntitlement(cu[0], plan);

    await client.query(
      `INSERT INTO payment_events (
         user_id, provider, provider_tracker, reference_id, plan, unlocked_exam, subscription,
         amount_total, currency, status, raw_payload
       ) VALUES ($1,'safepay',$2,$3,$4,$5,$6,$7,$8,'completed',$9::jsonb)`,
      [
        checkout.user_id, tracker, generateReferenceId(), plan.key, plan.unlocked_exam, plan.subscription,
        checkout.amount, checkout.currency, JSON.stringify(rawPayload || {}),
      ],
    );
    const { rows: updated } = await client.query(
      `UPDATE users SET subscription = $2, unlocked_exam = $3, updated_at = NOW()
       WHERE id = $1 RETURNING ${USER_RETURNING}`,
      [checkout.user_id, next.subscription, next.unlocked_exam],
    );
    await client.query(
      `UPDATE payment_checkouts SET status = 'completed', updated_at = NOW() WHERE id = $1`,
      [checkout.id],
    );
    await client.query("COMMIT");
    return { alreadyProcessed: false, user: updated[0], checkout };
  } catch (err) {
    await client.query("ROLLBACK").catch(() => {});
    throw err;
  } finally {
    client.release();
  }
};

import Joi from "joi";
import { createCheckoutSchema, confirmSchema } from "../validator/payment.validator.js";
import { getPlanCatalog, getPlan, formatPkr, priceForUser } from "../services/planCatalog.js";
import {
  getSafepayConfig,
  isSafepayConfigured,
  fetchTracker,
  isPaidState,
  verifyWebhookSignature,
} from "../services/safepay.service.js";
import { startCheckout, fulfillCheckout } from "../services/payment.service.js";
import { planAddsAccess } from "../services/entitlement.js";
import { previewRefund, refundPayment, finalizeRefund } from "../services/refund.service.js";
import {
  findCheckoutByRef,
  markCheckoutFailed,
  recordWebhookEvent,
  findPaymentByTracker,
  listPaymentEventsForUser,
} from "../models/payment.model.js";
import { findUserById } from "../../M1_Identity/user.model.js";
import { resolveUnlockedExam, resolveSubscription } from "../../../utils/helpers.js";

const appBaseUrl = () => process.env.APP_PUBLIC_URL || process.env.CLIENT_URL || "http://localhost:5173";

const backendBase = (req) =>
  (process.env.BACKEND_PUBLIC_URL || `${req.protocol}://${req.get("host")}`).replace(/\/$/, "");

const unlockedUserPayload = (user) => ({
  id: user.id,
  full_name: user.full_name,
  email: user.email,
  role: user.role,
  subscription: resolveSubscription(user),
  preference: user.preference,
  unlocked_exam: resolveUnlockedExam(user),
});

export const listPlans = async (req, res) => {
  const catalog = getPlanCatalog();
  // User ke hisaab se plans: jo access pehle se hai wo nahi, aur Premium student ko nahi dikhana
  let user = null;
  try {
    user = await findUserById(req.user.id);
  } catch (_) {
    user = null;
  }
  // Plan A: sirf wahi plans jin se naya paid exam milta ho (Premium bhi, jab tak dono exams paid na hon)
  const visible = Object.values(catalog).filter((p) => !user || planAddsAccess(user, p));
  const descs = {
    basic_ielts: "Unlock all IELTS premium mocks",
    basic_pte: "Unlock all PTE premium mocks",
    premium: "Unlock all IELTS and PTE premium mocks",
  };
  return res.json({
    success: true,
    all_unlocked: !!user && visible.length === 0,
    data: visible.map((p) => {
      const price = priceForUser(user, p);
      return {
      plan: p.key,
      label: price.is_upgrade ? "Upgrade to Premium" : p.label,
      price: price.amount / 100,
      amount: price.amount,
      price_label: formatPkr(price.amount),
      full_price_label: formatPkr(price.full_amount),
      is_upgrade: price.is_upgrade,
      currency: p.currency,
      unlocked_exam: p.unlocked_exam,
      subscription: p.subscription,
      desc: descs[p.key],
      };
    }),
    safepay_configured: isSafepayConfigured(),
  });
};

export const createCheckoutSession = async (req, res) => {
  try {
    if (!isSafepayConfigured()) {
      return res.status(503).json({ success: false, message: "Payments are not configured on the server" });
    }
    const { error, value } = createCheckoutSchema.validate(req.body);
    if (error) return res.status(400).json({ success: false, message: error.details[0].message });
    if (!getPlan(value.plan)) return res.status(400).json({ success: false, message: "Invalid plan" });

    const user = await findUserById(req.user.id);
    if (!user) return res.status(404).json({ success: false, message: "User not found" });

    const base = `${backendBase(req)}/api/v1/payments`;
    const result = await startCheckout({
      user,
      planKey: value.plan,
      redirectUrl: `${base}/return`,
      cancelUrl: `${base}/cancel`,
    });

    return res.status(200).json({
      success: true,
      data: {
        // session_id kept = tracker so existing Flutter clients keep working
        session_id: result.tracker,
        sessionId: result.tracker,
        tracker: result.tracker,
        order_id: result.orderId,
        checkout_url: result.checkoutUrl,
        url: result.checkoutUrl,
        plan: value.plan,
        amount: result.amount,
        currency: result.plan.currency,
      },
    });
  } catch (error) {
    console.error("createCheckoutSession:", error.message);
    const status = error.status || 500;
    return res.status(status).json({ success: false, message: status === 500 ? "Failed to create checkout" : error.message });
  }
};

export const confirmCheckoutSession = async (req, res) => {
  try {
    const { error, value } = confirmSchema.validate({ ...req.query, ...req.body }, { stripUnknown: true });
    if (error) return res.status(400).json({ success: false, message: "tracker or order_id required" });

    const tracker = value.tracker || value.session_id;
    const checkout = await findCheckoutByRef({ tracker, orderId: value.order_id });
    if (!checkout || checkout.user_id !== req.user.id) {
      return res.status(404).json({ success: false, message: "Checkout not found" });
    }

    let result;
    if (checkout.status === "completed") {
      result = await fulfillCheckout({ tracker: checkout.provider_tracker });
    } else {
      if (!checkout.provider_tracker) {
        return res.status(400).json({ success: false, message: "Payment not started" });
      }
      const status = await fetchTracker(checkout.provider_tracker);
      if (!isPaidState(status.state)) {
        return res.status(400).json({ success: false, message: "Payment not completed yet", payment_status: status.state });
      }
      result = await fulfillCheckout({ tracker: checkout.provider_tracker, rawPayload: { via: "confirm", state: status.state } });
    }

    const user = result.user || (await findUserById(req.user.id));
    const unlockedUser = unlockedUserPayload(user);
    return res.json({ success: true, alreadyProcessed: result.alreadyProcessed, user: unlockedUser, data: { user: unlockedUser } });
  } catch (error) {
    console.error("confirmCheckoutSession:", error.message);
    return res.status(error.status || 500).json({ success: false, message: error.status ? error.message : "Confirm failed" });
  }
};

/**
 * Safepay webhook. Mounted with express.raw BEFORE express.json.
 * Signature is ALWAYS verified (no dev bypass). Errors return 500 so Safepay retries.
 */
export const safepayWebhook = async (req, res) => {
  const cfg = getSafepayConfig();
  const raw = req.body;
  const signature = req.headers["x-sfpy-signature"];
  if (!cfg.webhookSecret || !Buffer.isBuffer(raw) || !verifyWebhookSignature(raw, signature, cfg.webhookSecret)) {
    return res.status(400).send("Invalid signature");
  }

  let event;
  try {
    event = JSON.parse(raw.toString("utf8"));
  } catch {
    return res.status(400).send("Invalid payload");
  }

  try {
    const data = event.data || {};
    const tracker = data.tracker;
    if (event.type === "payment.succeeded" && tracker) {
      if (!data.state || data.state === "TRACKER_ENDED") {
        await fulfillCheckout({ tracker, rawPayload: event });
      }
    } else if (event.type === "payment.failed" && tracker) {
      await markCheckoutFailed(tracker);
    } else if (event.type === "payment.refunded" && tracker) {
      const payment = await findPaymentByTracker(tracker);
      if (payment && payment.status !== "refunded" && payment.status !== "partially_refunded") {
        // Our own admin refund finalizes itself; this covers refunds made from the Safepay dashboard.
        const full = data.state === "TRACKER_REFUNDED" || payment.refund_type === "full";
        const type = payment.status === "refunding" ? payment.refund_type : full ? "full" : "half";
        await finalizeRefund({ tracker, type, amount: undefined, reason: payment.status === "refunding" ? null : "Refunded via Safepay" });
      }
    }
    // authorization.reversed / void.succeeded: acknowledged, no action needed for card purchases
    await recordWebhookEvent({ eventToken: event.token, eventType: event.type });
    return res.json({ received: true });
  } catch (error) {
    if (error.status === 404) {
      // Not one of ours (e.g. other tracker on the same merchant): acknowledge, don't retry forever.
      console.warn("[Safepay] webhook for unknown tracker ignored");
      return res.json({ received: true });
    }
    console.error("safepayWebhook:", error.message);
    return res.status(500).send("Webhook handler error");
  }
};

const refundBodySchema = Joi.object({ reason: Joi.string().trim().allow("").max(500).optional() });

export const adminRefundPreview = async (req, res) => {
  try {
    return res.json({ success: true, data: await previewRefund(req.params.id) });
  } catch (error) {
    return res.status(error.status || 500).json({ success: false, message: error.status ? error.message : "Failed to load refund details" });
  }
};

export const adminRefundPayment = async (req, res) => {
  try {
    const { error, value } = refundBodySchema.validate(req.body || {});
    if (error) return res.status(400).json({ success: false, message: error.details[0].message });
    const result = await refundPayment({ paymentId: req.params.id, adminId: req.user.id, reason: value.reason || null });
    return res.json({
      success: true,
      message: "Refund completed",
      data: {
        payment_id: result.payment.id,
        status: result.payment.status,
        refund_type: result.payment.refund_type,
        refunded_amount: result.payment.refunded_amount,
        access_after: result.entitlement,
        already_processed: result.alreadyProcessed,
      },
    });
  } catch (error) {
    console.error("adminRefundPayment:", error.message);
    return res.status(error.status || 500).json({ success: false, message: error.status ? error.message : "Refund failed", code: error.code });
  }
};

const landingPage = (title, message) => `<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>${title}</title>
<style>body{font-family:system-ui,sans-serif;display:flex;min-height:100vh;align-items:center;justify-content:center;background:#f5f7fb;margin:0}
.c{background:#fff;padding:32px;border-radius:16px;max-width:360px;text-align:center;box-shadow:0 4px 24px #0001}h1{font-size:20px}p{color:#555}</style></head>
<body><div class="c"><h1>${title}</h1><p>${message}</p></div></body></html>`;

export const paymentReturnPage = (_req, res) =>
  res.type("html").send(landingPage("Payment received", "Go back to the Testiva app and tap \"I've paid\" to unlock your plan."));

export const paymentCancelPage = (_req, res) =>
  res.type("html").send(landingPage("Payment cancelled", "No charge was made. You can return to the Testiva app."));

export const getMyEntitlements = async (req, res) => {
  try {
    const user = await findUserById(req.user.id);
    if (!user) return res.status(404).json({ success: false, message: "User not found" });
    const subscription = resolveSubscription(user);
    return res.json({
      success: true,
      data: {
        plan: subscription,
        subscription,
        preference: user.preference,
        unlocked_exam: resolveUnlockedExam(user),
        status: subscription === "free" ? "inactive" : "active",
        renews_at: null,
        app_base: appBaseUrl(),
      },
    });
  } catch {
    return res.status(500).json({ success: false, message: "Failed" });
  }
};

export const listMyInvoices = async (req, res) => {
  try {
    const page = Math.max(1, parseInt(req.query.page, 10) || 1);
    const limit = Math.min(50, Math.max(1, parseInt(req.query.limit, 10) || 20));
    const { items, total } = await listPaymentEventsForUser(req.user.id, { limit, offset: (page - 1) * limit });
    return res.json({
      success: true,
      data: {
        items: items.map((r) => ({
          id: r.id,
          reference_id: r.reference_id,
          plan: r.plan,
          subscription: r.subscription,
          unlocked_exam: r.unlocked_exam,
          amount_total: r.amount_total,
          currency: r.currency,
          status: r.status,
          refunded_amount: r.refunded_amount || 0,
          refund_type: r.refund_type,
          refunded_at: r.refunded_at,
          created_at: r.created_at,
        })),
        meta: { page, limit, total, total_pages: Math.ceil(total / limit) || 1 },
      },
    });
  } catch (error) {
    console.error("listMyInvoices:", error.message);
    return res.status(500).json({ success: false, message: "Failed to load invoices" });
  }
};

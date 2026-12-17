import crypto from "node:crypto";

const HOSTS = {
  sandbox: "https://sandbox.api.getsafepay.com",
  production: "https://api.getsafepay.com",
};

export const getSafepayConfig = (env = process.env) => {
  const mode = env.SAFEPAY_ENV === "production" ? "production" : "sandbox";
  return {
    mode,
    host: HOSTS[mode],
    publicKey: env.SAFEPAY_PUBLIC_API_KEY || "",
    secretKey: env.SAFEPAY_SECRET_KEY || "",
    webhookSecret: env.SAFEPAY_WEBHOOK_SECRET || "",
  };
};

export const isSafepayConfigured = (env = process.env) => {
  const c = getSafepayConfig(env);
  return Boolean(c.publicKey && c.secretKey && c.webhookSecret);
};

// Lazy client so the server boots without keys; tests inject a fake.
let injectedClient = null;
export const setSafepayClientForTests = (client) => {
  injectedClient = client;
};

const getClient = async () => {
  if (injectedClient) return injectedClient;
  const { default: Safepay } = await import("@sfpy/node-core");
  const c = getSafepayConfig();
  return new Safepay(c.secretKey, { authType: "secret", host: c.host });
};

const unwrap = (res) => (res && res.data !== undefined ? res.data : res);

/**
 * Create tracker -> passport token -> hosted checkout URL.
 * amount is integer paisa. orderId (our checkout row id) is echoed back in webhooks via metadata.
 */
export const createHostedCheckout = async ({ amount, orderId, redirectUrl, cancelUrl, env = process.env }) => {
  const cfg = getSafepayConfig(env);
  const client = await getClient();

  const setup = unwrap(
    await client.payments.session.setup({
      merchant_api_key: cfg.publicKey,
      intent: "CYBERSOURCE",
      mode: "payment",
      currency: "PKR",
      amount,
      metadata: { order_id: orderId, source: "testiva" },
    }),
  );
  const tracker = setup?.tracker?.token;
  if (!tracker) throw new Error("Safepay did not return a tracker token");

  const passport = unwrap(await client.client.passport.create());
  const tbt = typeof passport === "string" ? passport : passport?.token || passport?.tbt;
  if (!tbt) throw new Error("Safepay did not return an authentication token");

  const checkoutUrl = client.checkout.createCheckoutUrl({
    env: cfg.mode,
    tbt,
    tracker,
    source: "hosted",
    order_id: orderId,
    redirect_url: redirectUrl,
    cancel_url: cancelUrl,
  });
  return { tracker, checkoutUrl };
};

/** Server-side status check (confirm endpoint). Returns { state, amount, currency }. */
export const fetchTracker = async (trackerToken) => {
  const client = await getClient();
  const res = unwrap(await client.reporter.payments.fetch(trackerToken));
  const t = res?.tracker || res;
  const quote = t?.purchase_totals?.quote_amount;
  return { state: t?.state || null, amount: quote?.amount ?? null, currency: quote?.currency ?? null, raw: t };
};

export const isPaidState = (state) => state === "TRACKER_ENDED";

/**
 * Refund API call. Payload field names are NOT yet verified against sandbox
 * (Phase 0 item) - kept in this one function so it is a one-line fix.
 */
export const refundTracker = async (trackerToken, { amount, reason } = {}) => {
  const client = await getClient();
  return unwrap(await client.order.cancel.refund(trackerToken, { amount, currency: "PKR", reason }));
};

/** HMAC-SHA512 over the raw request body, hex digest, timing-safe compare. */
export const verifyWebhookSignature = (rawBody, signature, secret) => {
  if (!rawBody || !signature || !secret) return false;
  const expected = crypto.createHmac("sha512", secret).update(rawBody).digest("hex");
  const a = Buffer.from(expected, "utf8");
  const b = Buffer.from(String(signature).trim().toLowerCase(), "utf8");
  return a.length === b.length && crypto.timingSafeEqual(a, b);
};

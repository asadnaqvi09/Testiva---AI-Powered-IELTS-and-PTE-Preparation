import test from "node:test";
import assert from "node:assert/strict";
import crypto from "node:crypto";
import { getPlanCatalog, formatPkr } from "../../src/modules/M8_Payment/services/planCatalog.js";
import { computeRefund } from "../../src/modules/M8_Payment/services/refundPolicy.js";
import { verifyWebhookSignature, createHostedCheckout, setSafepayClientForTests } from "../../src/modules/M8_Payment/services/safepay.service.js";

test("plan prices in paisa, env override", () => {
  const p = getPlanCatalog({});
  assert.equal(p.basic_ielts.amount, 39900);
  assert.equal(p.premium.amount, 69900);
  assert.equal(getPlanCatalog({ PAYMENT_BASIC_PRICE_PKR: "10" }).basic_pte.amount, 1000);
  assert.equal(formatPkr(19950), "Rs 199.50");
});

const day = 86400000;
const pay = (days, extra = {}) => ({ amount_total: 39900, status: "completed", refunded_amount: 0, created_at: new Date(Date.now() - days * day), ...extra });
test("refund policy windows", () => {
  assert.deepEqual([computeRefund(pay(0)).type, computeRefund(pay(0)).amount], ["full", 39900]);
  assert.equal(computeRefund(pay(15)).type, "full");
  const h = computeRefund(pay(16));
  assert.deepEqual([h.type, h.amount], ["half", 19950]);
  assert.equal(computeRefund(pay(90)).type, "half");
  assert.equal(computeRefund(pay(91)).eligible, false);
  assert.equal(computeRefund(pay(1, { refunded_amount: 100 })).eligible, false);
  assert.equal(computeRefund(pay(1, { status: "refunded" })).eligible, false);
});

test("webhook HMAC-SHA512", () => {
  const body = Buffer.from('{"type":"payment.succeeded"}');
  const sig = crypto.createHmac("sha512", "s3cret").update(body).digest("hex");
  assert.equal(verifyWebhookSignature(body, sig, "s3cret"), true);
  assert.equal(verifyWebhookSignature(body, sig, "wrong"), false);
  assert.equal(verifyWebhookSignature(body, "", "s3cret"), false);
  assert.equal(verifyWebhookSignature(body, sig.slice(2), "s3cret"), false);
});

test("createHostedCheckout flow with fake client", async () => {
  const calls = [];
  setSafepayClientForTests({
    payments: { session: { setup: async (p) => { calls.push(p); return { data: { tracker: { token: "track_1" } } }; } } },
    client: { passport: { create: async () => ({ data: "tbt_abc" }) } },
    checkout: { createCheckoutUrl: (p) => `https://x/?t=${p.tracker}&b=${p.tbt}&e=${p.env}` },
  });
  const r = await createHostedCheckout({ amount: 39900, orderId: "o1", redirectUrl: "r", cancelUrl: "c", env: { SAFEPAY_PUBLIC_API_KEY: "pub" } });
  assert.equal(r.tracker, "track_1");
  assert.equal(r.checkoutUrl, "https://x/?t=track_1&b=tbt_abc&e=sandbox");
  assert.equal(calls[0].amount, 39900);
  assert.equal(calls[0].metadata.order_id, "o1");
  setSafepayClientForTests(null);
});

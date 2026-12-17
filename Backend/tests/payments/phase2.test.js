import test from "node:test";
import assert from "node:assert/strict";
import crypto from "node:crypto";
import { mergeEntitlement } from "../../src/modules/M8_Payment/services/entitlement.js";

const basicI = { subscription: "basic", unlocked_exam: "IELTS" };
const basicP = { subscription: "basic", unlocked_exam: "PTE" };
const prem = { subscription: "premium", unlocked_exam: "BOTH" };

test("first purchase from free", () => {
  assert.deepEqual(mergeEntitlement({ subscription: "free", unlocked_exam: null }, basicI), basicI);
});
test("IELTS + PTE basic becomes BOTH, still basic", () => {
  assert.deepEqual(mergeEntitlement(basicI, basicP), { subscription: "basic", unlocked_exam: "BOTH" });
});
test("premium never downgraded by basic repurchase", () => {
  assert.deepEqual(mergeEntitlement(prem, basicI), prem);
});
test("basic upgrades to premium", () => {
  assert.deepEqual(mergeEntitlement(basicI, prem), prem);
});
test("same plan repurchase keeps access", () => {
  assert.deepEqual(mergeEntitlement(basicI, basicI), basicI);
});

// Webhook must reject bad/missing signatures BEFORE touching the database.
process.env.SAFEPAY_WEBHOOK_SECRET = "whsec_test";
const { safepayWebhook } = await import("../../src/modules/M8_Payment/controller/payment.controller.js");
const mockRes = () => {
  const r = { code: 200, body: null };
  r.status = (c) => { r.code = c; return r; };
  r.send = (b) => { r.body = b; return r; };
  r.json = (b) => { r.body = b; return r; };
  return r;
};
test("webhook rejects missing signature", async () => {
  const res = mockRes();
  await safepayWebhook({ body: Buffer.from("{}"), headers: {} }, res);
  assert.equal(res.code, 400);
});
test("webhook rejects wrong signature", async () => {
  const res = mockRes();
  const body = Buffer.from('{"type":"payment.succeeded"}');
  const bad = crypto.createHmac("sha512", "other").update(body).digest("hex");
  await safepayWebhook({ body, headers: { "x-sfpy-signature": bad } }, res);
  assert.equal(res.code, 400);
});
test("webhook rejects parsed (non-raw) body", async () => {
  const res = mockRes();
  await safepayWebhook({ body: { type: "payment.succeeded" }, headers: { "x-sfpy-signature": "x" } }, res);
  assert.equal(res.code, 400);
});
test("webhook acks valid signature with unrelated event, no DB use", async () => {
  const res = mockRes();
  const body = Buffer.from('{"type":"something.else","data":{}}');
  const sig = crypto.createHmac("sha512", "whsec_test").update(body).digest("hex");
  await safepayWebhook({ body, headers: { "x-sfpy-signature": sig } }, res);
  assert.equal(res.code, 200);
  assert.deepEqual(res.body, { received: true });
});

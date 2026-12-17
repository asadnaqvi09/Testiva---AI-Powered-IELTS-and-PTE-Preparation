import test from "node:test";
import assert from "node:assert/strict";
import { recalcEntitlement } from "../../src/modules/M8_Payment/services/entitlement.js";

const bI = { subscription: "basic", unlocked_exam: "IELTS" };
const bP = { subscription: "basic", unlocked_exam: "PTE" };
const prem = { subscription: "premium", unlocked_exam: "BOTH" };

test("recalc: no remaining payments -> free/NULL", () => {
  assert.deepEqual(recalcEntitlement([]), { subscription: "free", unlocked_exam: null });
});
test("recalc: one basic IELTS left", () => {
  assert.deepEqual(recalcEntitlement([bI]), bI);
});
test("recalc: basic IELTS + basic PTE -> basic/BOTH", () => {
  assert.deepEqual(recalcEntitlement([bI, bP]), { subscription: "basic", unlocked_exam: "BOTH" });
});
test("recalc: premium wins", () => {
  assert.deepEqual(recalcEntitlement([bI, prem]), prem);
});

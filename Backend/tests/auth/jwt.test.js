import test from "node:test";
import assert from "node:assert/strict";

// Same secret on purpose: token-type checks must hold even when the secrets are misconfigured equal.
process.env.JWT_SECRET = "test-secret";
process.env.JWT_REFRESH_SECRET = "test-secret";
const { generateAccessToken, generateRefreshToken, verifyAccessToken, verifyRefreshToken } =
  await import("../../src/utils/jwt.js");

test("refresh token is rejected as an access token", () => {
  assert.throws(() => verifyAccessToken(generateRefreshToken("u1", 0)));
});

test("access token is rejected as a refresh token", () => {
  assert.throws(() => verifyRefreshToken(generateAccessToken({ id: "u1", role: "user" })));
});

test("valid tokens verify in their own role", () => {
  assert.equal(verifyAccessToken(generateAccessToken({ id: "u1", role: "user" })).id, "u1");
  assert.equal(verifyRefreshToken(generateRefreshToken("u1", 2)).tokenVersion, 2);
});

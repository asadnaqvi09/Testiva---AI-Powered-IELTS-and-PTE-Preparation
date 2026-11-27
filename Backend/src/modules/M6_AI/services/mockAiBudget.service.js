import { redisClient } from "../../../config/redis.js";
import { getMockAiMaxPerDay } from "../../../config/showcase.js";

// This is a comment: UTC day bucket — O(1) Redis INCR; space O(1) key per user/day
const utcDay = () => new Date().toISOString().slice(0, 10);

const budgetKey = (userId) => `ai:mock:budget:${userId}:${utcDay()}`;

/**
 * Reserve one Mock-Submit AI pipeline slot for today.
 * Time: O(1). Space: O(1) Redis key with ~25h TTL.
 * UX: over-limit attempts still sync R/L scores; W/S Gemini is skipped (not a hard 500).
 */
export const tryConsumeMockAiSlot = async (userId) => {
  const limit = getMockAiMaxPerDay();
  if (limit <= 0) {
    return { allowed: false, used: 0, limit, remaining: 0, reason: "mock_ai_disabled" };
  }

  const key = budgetKey(userId);
  try {
    const used = await redisClient.incr(key);
    if (used === 1) {
      // This is a comment: expire after ~25h so day rollover cleans itself
      await redisClient.expire(key, 90_000);
    }
    if (used > limit) {
      await redisClient.decr(key);
      return {
        allowed: false,
        used: limit,
        limit,
        remaining: 0,
        reason: "daily_mock_ai_budget",
      };
    }
    return {
      allowed: true,
      used,
      limit,
      remaining: Math.max(0, limit - used),
      reason: null,
    };
  } catch (err) {
    // This is a comment: Redis down → allow Gemini so core offline/mocks path still works
    console.warn("Mock AI budget check skipped (Redis):", err.message);
    return {
      allowed: true,
      used: null,
      limit,
      remaining: null,
      reason: "budget_unavailable",
    };
  }
};

/** Read-only peek — O(1). Does not consume a slot. */
export const peekMockAiBudget = async (userId) => {
  const limit = getMockAiMaxPerDay();
  try {
    const raw = await redisClient.get(budgetKey(userId));
    const used = Number(raw) || 0;
    return {
      used,
      limit,
      remaining: Math.max(0, limit - used),
    };
  } catch {
    return { used: null, limit, remaining: null };
  }
};

export const MOCK_AI_SKIP_FEEDBACK =
  "AI writing/speaking evaluation was skipped to protect the daily Gemini budget (Phase B showcase). Reading and Listening scores still apply. Try again tomorrow or raise MOCK_AI_MAX_PER_DAY.";

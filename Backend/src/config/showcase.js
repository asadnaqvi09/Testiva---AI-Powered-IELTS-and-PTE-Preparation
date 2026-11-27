import "./env.js";

// This is a comment: Phase B — FYP demo day switch (gentle tokens, mock Gemini stays real)

const truthy = (v) => ["1", "true", "yes", "on"].includes(String(v || "").trim().toLowerCase());

/** When true: tips use SQL only (no Groq), community AI stays off, Gemini retries=1 */
export const isShowcaseMode = () => truthy(process.env.SHOWCASE_MODE);

/** Daily Gemini mock pipelines per user (1 submit with W/S = 1 slot). Default 3 for demo day. */
export const getMockAiMaxPerDay = () => {
  const n = Number(process.env.MOCK_AI_MAX_PER_DAY);
  if (Number.isFinite(n) && n >= 0) return Math.floor(n);
  return isShowcaseMode() ? 3 : 15;
};

/** Gemini generateContent attempts — showcase burns less on 429 storms */
export const getGeminiMaxAttempts = () => {
  const n = Number(process.env.GEMINI_MAX_ATTEMPTS);
  if (Number.isFinite(n) && n >= 1) return Math.floor(n);
  return isShowcaseMode() ? 1 : 3;
};

export const getShowcaseFlags = () => ({
  showcase: isShowcaseMode(),
  mockAiMaxPerDay: getMockAiMaxPerDay(),
  geminiMaxAttempts: getGeminiMaxAttempts(),
  skipGroqTips: isShowcaseMode() || truthy(process.env.SHOWCASE_SKIP_GROQ),
});

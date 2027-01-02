import { processContentForModeration } from "../processors (Input Cleaning)/community.processor.js";

// OpenAI omni-moderation-latest: free, multilingual. Chalne ke liye COMMUNITY_AI_MODERATION=true aur OPENAI_API_KEY zaroori hai
const OPENAI_MODERATION_URL = "https://api.openai.com/v1/moderations";
const OPENAI_TIMEOUT_MS = 4000;

const isCommunityAiEnabled = () =>
  String(process.env.COMMUNITY_AI_MODERATION || "").toLowerCase() === "true" &&
  Boolean(process.env.OPENAI_API_KEY);

// Ek text ko OpenAI moderation se check karo; error par null (post allow ho jati hai)
const callOpenAiModeration = async (text) => {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), OPENAI_TIMEOUT_MS);
  try {
    const res = await fetch(OPENAI_MODERATION_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${process.env.OPENAI_API_KEY}`,
      },
      body: JSON.stringify({ model: "omni-moderation-latest", input: text }),
      signal: controller.signal,
    });
    if (!res.ok) throw new Error(`OpenAI moderation HTTP ${res.status}`);
    const data = await res.json();
    return data?.results?.[0] || null;
  } finally {
    clearTimeout(timer);
  }
};

const safeModerationFallback = () => ({
  isFlagged: false,
  flaggedBy: null,
  reason: null,
  severity: null,
  categories: [],
  preFilter: false,
  source: "allow",
});

const fromPreFilter = (processed) => {
  // This is a comment: O(f) over fixed flag keys — local rules, no network
  const dominantFlag = Object.entries(processed.flags).find(([, v]) => v)?.[0];
  return {
    isFlagged: true,
    flaggedBy: "local",
    reason: `Pre-filter: ${dominantFlag}`,
    severity: "medium",
    categories: Object.keys(processed.flags).filter((k) => processed.flags[k]),
    preFilter: true,
    source: "local",
  };
};

// OpenAI result -> hamari moderation shape (severity = sab se zyada category score)
const normalizeAiResult = (result) => {
  const flagged = Boolean(result?.flagged);
  if (!flagged) return { ...safeModerationFallback(), source: "openai" };
  const categories = Object.entries(result.categories || {})
    .filter(([, v]) => v)
    .map(([k]) => k);
  const top = Math.max(0, ...Object.values(result.category_scores || {}).map(Number));
  return {
    isFlagged: true,
    flaggedBy: "ai",
    reason: `Flagged by AI moderation: ${categories.join(", ") || "policy violation"}`,
    severity: top >= 0.8 ? "high" : top >= 0.5 ? "medium" : "low",
    categories,
    preFilter: false,
    source: "openai",
  };
};

export const moderatePost = async ({ title, content }) => {
  try {
    const processed = processContentForModeration(`${title || ""} ${content || ""}`);

    if (processed.preFilterTriggered) {
      return fromPreFilter(processed);
    }

    // Saaf posts foran publish; AI check sirf flag env on hone par
    if (!isCommunityAiEnabled()) {
      return {
        ...safeModerationFallback(),
        source: "local_pass",
      };
    }

    const result = await callOpenAiModeration(`${title || ""}\n${content || ""}`.trim());
    return normalizeAiResult(result);
  } catch (err) {
    console.warn("Community post moderation failed (allowing publish):", err.message);
    return safeModerationFallback();
  }
};

export const moderateComment = async ({ content }) => {
  try {
    const processed = processContentForModeration(content || "");

    if (processed.preFilterTriggered) {
      return fromPreFilter(processed);
    }

    if (!isCommunityAiEnabled()) {
      return {
        ...safeModerationFallback(),
        source: "local_pass",
      };
    }

    const result = await callOpenAiModeration(String(content || ""));
    return normalizeAiResult(result);
  } catch (err) {
    console.warn("Community comment moderation failed (allowing publish):", err.message);
    return safeModerationFallback();
  }
};

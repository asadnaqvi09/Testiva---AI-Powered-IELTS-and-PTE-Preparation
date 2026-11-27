import { processContentForModeration } from "../processors (Input Cleaning)/community.processor.js";
import {
  buildCommunityModerationPrompt,
  buildCommentModerationPrompt,
} from "../prompts/moderation.prompt.js";
import { generateJsonFromPrompt } from "../utils/gemini.helper.js";
import { isShowcaseMode } from "../../../config/showcase.js";

// This is a comment: Phase A/B — local + admin human path; Gemini assist opt-in only (off in showcase)
const isCommunityAiEnabled = () => {
  if (isShowcaseMode()) return false;
  return String(process.env.COMMUNITY_AI_MODERATION || "").toLowerCase() === "true";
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

const normalizeAiResult = (result, preFilter = false) => ({
  isFlagged: Boolean(result?.isFlagged),
  flaggedBy: result?.isFlagged ? "ai" : null,
  reason: result?.reason ?? null,
  severity: result?.severity ?? null,
  categories: Array.isArray(result?.categories) ? result.categories : [],
  preFilter,
  source: "gemini",
});

export const moderatePost = async ({ title, content }) => {
  try {
    const processed = processContentForModeration(`${title || ""} ${content || ""}`);

    if (processed.preFilterTriggered) {
      return fromPreFilter(processed);
    }

    // This is a comment: UX — clean posts publish instantly; Gemini reserved for Mock Submit quota
    if (!isCommunityAiEnabled()) {
      return {
        ...safeModerationFallback(),
        source: "local_pass",
      };
    }

    const prompt = buildCommunityModerationPrompt({
      title,
      content: processed.cleaned,
      preFlags: null,
    });
    const result = await generateJsonFromPrompt(prompt, 2);
    return normalizeAiResult(result, false);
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

    const prompt = buildCommentModerationPrompt({
      content: processed.cleaned,
      preFlags: null,
    });
    const result = await generateJsonFromPrompt(prompt, 2);
    return normalizeAiResult(result, false);
  } catch (err) {
    console.warn("Community comment moderation failed (allowing publish):", err.message);
    return safeModerationFallback();
  }
};

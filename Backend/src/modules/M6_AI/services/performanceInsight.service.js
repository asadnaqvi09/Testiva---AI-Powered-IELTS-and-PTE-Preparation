import { analyzeWeakness } from "../../../utils/weaknessAnalyzer.js";
import { redisClient } from "../../../config/redis.js";
import { isGroqConfigured } from "../../../config/groq.js";
import { getShowcaseFlags } from "../../../config/showcase.js";
import { generateJsonFromGroq } from "../utils/groq.helper.js";
import { buildModuleFocusPrompt } from "../prompts/performanceInsight.prompt.js";

const MODULES = ["Reading", "Writing", "Listening", "Speaking"];

// This is a comment: 24h tip cache — Home/Prep/Writing/Reading remounts reuse one tip (O(1) UX)
const CACHE_TTL_SEC = Number(process.env.RECOMMENDATION_CACHE_TTL_SEC) || 86_400;

const cacheKey = (userId, examType) =>
  `ai:rec:${userId}:${String(examType || "IELTS").toUpperCase()}`;

const pickWeakestModule = (sectionScores, examType) => {
  // This is a comment: k=4 modules — O(1) time/space for fixed skill set
  const entries = MODULES.map((name) => ({
    name,
    score: Number(sectionScores[name.toLowerCase()]) || 0,
  }));
  const hasAnyScore = entries.some((e) => e.score > 0);
  if (!hasAnyScore) {
    return (examType || "IELTS").toUpperCase() === "PTE" ? "Speaking" : "Writing";
  }
  entries.sort((a, b) => a.score - b.score);
  return entries[0].name;
};

const fallbackRecommendation = (examType, performance) => {
  const focusModule = pickWeakestModule(performance.sectionScores, examType);
  const score = Number(performance.sectionScores[focusModule.toLowerCase()]) || 0;
  const tips = {
    Reading: "Practice skimming and scanning — your Reading module needs the most attention right now.",
    Writing: "Focus on Writing Task 2 structure and coherence to lift your lowest band score.",
    Listening: "Drill Listening for signpost words and note-taking to strengthen your weakest area.",
    Speaking: "Record daily speaking answers and reduce filler words to improve your Speaking band.",
  };
  return {
    tip: tips[focusModule],
    focus_module: focusModule,
    reason:
      score > 0
        ? `Your ${focusModule} average (${score}) is your lowest section score.`
        : `Start with ${focusModule} — it typically offers the fastest band improvement for ${examType} learners.`,
    source: "sql_fallback",
  };
};

const readCache = async (key) => {
  try {
    const hit = await redisClient.get(key);
    if (!hit) return null;
    return JSON.parse(hit);
  } catch (err) {
    console.warn("Recommendation cache read skipped:", err.message);
    return null;
  }
};

const writeCache = async (key, value) => {
  try {
    // This is a comment: SETEX — O(1); TTL protects free Groq quota across screen navigations
    await redisClient.setex(key, CACHE_TTL_SEC, JSON.stringify(value));
  } catch (err) {
    console.warn("Recommendation cache write skipped:", err.message);
  }
};

const normalizeGroqRecommendation = (json) => {
  const focusModule = MODULES.find(
    (m) => m.toLowerCase() === String(json?.focus_module || "").toLowerCase(),
  );
  if (!json?.tip || !focusModule) {
    throw new Error("Incomplete Groq recommendation");
  }
  return {
    tip: String(json.tip).trim(),
    focus_module: focusModule,
    reason: String(json.reason || "").trim() || `Focus on ${focusModule} to improve your band.`,
    source: "groq",
  };
};

/**
 * Phase A recommendation lane:
 * 1) Redis cache hit → return (best UX, zero tokens)
 * 2) Groq Llama if GROQ_API_KEY set
 * 3) no-LLM SQL tip from weakness aggregates
 *
 * Mock Submit scoring stays on Gemini (unchanged).
 */
export const getModuleFocusRecommendation = async (userId, examType = "IELTS") => {
  const exam = String(examType || "IELTS").toUpperCase();
  const key = cacheKey(userId, exam);

  const cached = await readCache(key);
  if (cached?.tip && cached?.focus_module) {
    return { ...cached, source: cached.source || "cache", cached: true };
  }

  const performance = await analyzeWeakness(userId);
  const { skipGroqTips } = getShowcaseFlags();

  // This is a comment: Phase B showcase — SQL tip only so Groq/Gemini stay free for Mock Submit
  if (!skipGroqTips && isGroqConfigured()) {
    try {
      const prompt = buildModuleFocusPrompt(exam, performance);
      // gpt-oss reasoning model hai: 300 tokens soch mein khatam ho jate the (khali jawab, HTTP 400)
      const json = await generateJsonFromGroq(prompt, 2, {
        maxTokens: 1200,
        reasoningEffort: "low",
      });
      const recommendation = normalizeGroqRecommendation(json);
      await writeCache(key, recommendation);
      return { ...recommendation, cached: false };
    } catch (err) {
      console.warn("Groq recommendation unavailable, using SQL tip:", err.message);
    }
  }

  const fallback = fallbackRecommendation(exam, performance);
  if (skipGroqTips) {
    fallback.source = "showcase_sql";
  }
  await writeCache(key, fallback);
  return { ...fallback, cached: false };
};

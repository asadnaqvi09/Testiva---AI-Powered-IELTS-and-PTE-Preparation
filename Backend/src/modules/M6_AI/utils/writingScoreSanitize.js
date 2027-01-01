/**
 * Pre-Gemini fast-path classification for writing responses.
 * Empty / gibberish / tiny answers skip the model and get an instant low band.
 */

const PLACEHOLDER_RE =
  /^(hello|hi|hey|test|testing|ok|okay|yes|no|yeah|asdf|qwerty)([.!?\s]*)$/i;

/**
 * Task ki word-limit: pehle min_words, warna question text se ("between 5 and 75 words").
 * Fast-path ka "too short" threshold: task ka minimum, lekin 20 se zyada kabhi nahi
 * (Summarize Written Text mein 5-75 words allowed hain, essay wala 20 yahan galat tha).
 */
export const resolveMinWords = (questionText = "", minWords = 0) => {
  const given = Number(minWords) || 0;
  if (given > 0) return given;
  const m = String(questionText || "").match(/between\s+(\d+)\s+and\s+\d+\s+words/i);
  return m ? Number(m[1]) : 0;
};

/**
 * @returns {'empty'|'gibberish'|'too_short'|'ok'}
 */
export const classifyWritingText = (text, opts = {}) => {
  const raw = String(text || "").trim();
  if (!raw) return "empty";

  const words = raw.split(/\s+/).filter((w) => w.length > 0);
  if (words.length === 0) return "empty";

  const joined = words.join(" ").toLowerCase();
  if (PLACEHOLDER_RE.test(joined)) return "gibberish";

  const letters = (raw.match(/[a-zA-Z]/g) || []).length;
  const letterRatio = letters / Math.max(raw.replace(/\s/g, "").length, 1);
  if (raw.length >= 6 && letterRatio < 0.5) return "gibberish";

  if (letters >= 8) {
    const vowels = (raw.match(/[aeiouAEIOU]/g) || []).length;
    if (vowels / letters < 0.12) return "gibberish";
  }

  // Single smashed token without spaces (e.g. huahahhjisiwhwh)
  if (words.length === 1 && words[0].length >= 8) {
    const w = words[0];
    const uniq = new Set(w.toLowerCase().split(""));
    if (uniq.size <= 6 || !/[aeiou]/i.test(w)) return "gibberish";
  }

  const unique = new Set(words.map((w) => w.toLowerCase()));
  if (unique.size === 1 && words.length <= 5) return "gibberish";

  const minWords = Number(opts.minWords) || 0;
  const tooShortBelow = minWords > 0 ? Math.min(minWords, 20) : 20;
  if (words.length < tooShortBelow) return "too_short";
  return "ok";
};

const tipFor = (quality, wordCount, examType = "IELTS") => {
  if (quality === "empty") {
    return "No essay was submitted. Write a full response that addresses the task.";
  }
  if (quality === "gibberish") {
    return "This response is not meaningful English. Write a clear essay that answers the question.";
  }
  const shortMsg = `Response is too short (${wordCount} word${wordCount === 1 ? "" : "s"}).`;
  if ((examType || "").toUpperCase() === "PTE") {
    return `${shortMsg} Write a complete response that meets the word limit given in the task.`;
  }
  return `${shortMsg} IELTS writing needs a developed essay (typically 150+ / 250+ words).`;
};

/**
 * Instant low-band score object (same shape as scoreWritingFromModel output).
 */
export const buildWritingFastPathScore = (rawText, examType = "IELTS", opts = {}) => {
  const text = String(rawText || "").trim();
  const wordCount = text ? text.split(/\s+/).filter(Boolean).length : 0;
  const quality = classifyWritingText(text, opts);

  let band = 1;
  if (quality === "empty") band = 1;
  else if (quality === "gibberish") band = 1;
  else if (quality === "too_short") band = wordCount < 8 ? 1.5 : 2.5;

  if ((examType || "").toUpperCase() === "PTE") {
    band = Math.round(band);
  }

  const tip = tipFor(quality, wordCount, examType);
  return {
    overall_band_score: band,
    task_response_score: band,
    coherence_cohesion_score: band,
    lexical_resource_score: band,
    grammatical_range_score: band,
    detailed_analysis: {
      source: "fast_path",
      quality,
      word_count: wordCount,
    },
    improvement_suggestions: tip,
    overall_comment: tip,
    word_count: wordCount,
    _fast_path: true,
    _fast_path_reason: quality,
  };
};

export const shouldUseWritingFastPath = (text, opts = {}) =>
  classifyWritingText(text, opts) !== "ok";

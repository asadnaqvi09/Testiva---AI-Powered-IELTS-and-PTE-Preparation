/**
 * Post-AI guardrails so placeholder / non-answers cannot inflate speaking bands.
 */

const PLACEHOLDER_RE =
  /^(hello|hi|hey|test|testing|ok|okay|yes|no|yeah|yep|nope|um+|uh+|hmm+|ah+|oh+|bye|thanks|thank you)([.!?\s]*)$/i;

const FILLER_ONLY_RE = /^(um+|uh+|hmm+|ah+|oh+|like|you know)(\s+(um+|uh+|hmm+|ah+|oh+|like|you know))*[.!?\s]*$/i;

const roundHalf = (n) => Math.round(Number(n) * 2) / 2;

const clampBand = (n, max = 9, min = 1) => {
  const v = roundHalf(n);
  if (!Number.isFinite(v) || v <= 0) return min;
  return Math.min(max, Math.max(min, v));
};

// "blah blah", "la la la" jaisi awazein: asli English nahi (gibberish)
const NONSENSE_TOKEN_RE = /^(bla+h*|blah+|la+|na+|ha+h*|hah+|lol|asdf|qwerty)$/i;

/** PTE "Personal Introduction" score nahi hota (sirf record hoti hai). */
export const isUnscoredSpeakingPrompt = (questionText = "", subType = "") => {
  if (/personal[_\s-]*intro/i.test(String(subType || ""))) return true;
  const head = String(questionText || "").slice(0, 80);
  return /\[\s*personal introduction/i.test(head) || /personal introduction\s*[\u2014\u2013-]\s*not scored/i.test(head);
};

/** Answer Short Question mein 1-2 lafz ka jawab bilkul theek hota hai. */
export const isShortAnswerPrompt = (questionText = "") =>
  /answer short question/i.test(String(questionText || "").slice(0, 80));

const normalizeWords = (text) =>
  String(text || "")
    .toLowerCase()
    .replace(/[^a-z0-9'\s]/g, " ")
    .split(/\s+/)
    .filter(Boolean);

/**
 * @returns {'empty'|'gibberish'|'placeholder'|'too_short'|'ok'}
 * opts.shortAnswer: Answer Short Question (1-2 lafz ka asli jawab fast-path nahi hoga)
 */
export const classifySpeakingTranscript = (transcript, opts = {}) => {
  const raw = String(transcript || "").trim();
  if (
    !raw ||
    /^no speech detected$/i.test(raw) ||
    /^\[?silence\]?$/i.test(raw)
  ) {
    return "empty";
  }
  const words = normalizeWords(raw);
  if (words.length === 0) return "empty";

  const joined = words.join(" ");
  if (PLACEHOLDER_RE.test(joined) || FILLER_ONLY_RE.test(joined)) {
    return "placeholder";
  }
  // Nonsense awazein ("blah blah", "la la la") ya ek hi lafz baar baar: har length par gibberish (band 1)
  const unique = new Set(words);
  if (words.length >= 2 && words.every((w) => NONSENSE_TOKEN_RE.test(w))) {
    return "gibberish";
  }
  if (words.length >= 2 && unique.size === 1) {
    return "gibberish";
  }
  if (words.length >= 6 && unique.size <= 2) {
    return "gibberish";
  }
  if (opts.shortAnswer) {
    // Answer Short Question: asli 1-3 lafz ka jawab AI tak jaye
    return "ok";
  }
  if (words.length <= 3) return "placeholder";
  if (words.length < 8) return "too_short";
  return "ok";
};

const applyCap = (feedback, maxBand, tip) => {
  const out = { ...feedback };
  const keys = [
    "overall_band_score",
    "fluency_coherence_score",
    "lexical_resource_score",
    "grammatical_range_score",
  ];
  for (const k of keys) {
    const cur = Number(out[k]);
    out[k] = clampBand(Number.isFinite(cur) && cur > 0 ? Math.min(cur, maxBand) : maxBand, maxBand, 1);
  }
  out.task_relevant = false;
  const existingTip = String(out.improvement_tips || "").trim();
  out.improvement_tips = existingTip
    ? `${tip} ${existingTip}`
    : tip;
  out._sanitized = true;
  out._sanitize_reason = tip;
  return out;
};

/**
 * Instant low band when transcript is already known to be inadequate (skip Gemini).
 */
export const buildSpeakingFastPathFeedback = (transcript, opts = {}) => {
  const quality = classifySpeakingTranscript(transcript, opts);
  let band = 1;
  let tip =
    "No clear speech was detected. Record a full answer to the question.";
  if (quality === "gibberish") {
    band = 1;
    tip =
      "Your response did not contain real English words. Listen to the prompt and answer in clear English.";
  } else if (quality === "placeholder") {
    band = 1.5;
    tip =
      "This response was too short or not a real answer (e.g. only a greeting). Speak in full sentences that address the question.";
  } else if (quality === "too_short") {
    band = 2.5;
    tip =
      "Answer was underdeveloped. Expand with reasons and examples for a higher band.";
  } else if (quality === "ok") {
    return null;
  }
  return {
    overall_band_score: band,
    fluency_coherence_score: band,
    lexical_resource_score: band,
    grammatical_range_score: band,
    pronunciation_feedback: "Could not assess meaningful speech.",
    improvement_tips: tip,
    transcribed_text: String(transcript || "").trim(),
    task_relevant: false,
    _eval_source: "fast_path",
    _fast_path: true,
    _fast_path_reason: quality,
  };
};

export const shouldUseSpeakingFastPath = (transcript, opts = {}) => {
  const q = classifySpeakingTranscript(transcript, opts);
  return q === "empty" || q === "gibberish" || q === "placeholder" || q === "too_short";
};

/**
 * Cap inflated Gemini scores when transcript quality is clearly inadequate.
 */
export const sanitizeSpeakingFeedback = (feedbackJson, transcriptHint = "", opts = {}) => {
  const fb = { ...(feedbackJson || {}) };
  const transcript =
    fb.transcribed_text || transcriptHint || "";
  const quality = classifySpeakingTranscript(transcript, opts);

  // Always normalize numeric bands to half-steps in range.
  for (const k of [
    "overall_band_score",
    "fluency_coherence_score",
    "lexical_resource_score",
    "grammatical_range_score",
  ]) {
    if (fb[k] != null) fb[k] = clampBand(fb[k], 9, 1);
  }

  if (fb.task_relevant === false && quality === "ok") {
    // Model flagged irrelevant — still cap hard if overall is somehow high
    if (Number(fb.overall_band_score) > 3) {
      return applyCap(
        fb,
        2.5,
        "Response did not adequately address the question.",
      );
    }
  }

  if (quality === "empty") {
    const raw = String(transcript || "").trim();
    const explicitSilence =
      !raw ||
      /^no speech detected$/i.test(raw) ||
      /^\[?silence\]?$/i.test(raw);
    // Audio-native eval may omit transcript — do not invent a silence penalty.
    if (!explicitSilence && fb._eval_source === "audio_native") {
      if (fb.task_relevant === false && Number(fb.overall_band_score) > 2.5) {
        return applyCap(
          fb,
          2.0,
          "Response did not adequately address the question.",
        );
      }
      return fb;
    }
    return applyCap(
      fb,
      1.0,
      "No clear speech was detected. Record a full answer to the question.",
    );
  }
  if (quality === "gibberish") {
    return applyCap(
      fb,
      1.0,
      "Your response did not contain real English words. Listen to the prompt and answer in clear English.",
    );
  }
  if (quality === "placeholder") {
    return applyCap(
      fb,
      2.0,
      "This response was too short or not a real answer (e.g. only a greeting). Speak in full sentences that address the question.",
    );
  }
  if (quality === "too_short") {
    const capped = Math.min(Number(fb.overall_band_score) || 3, 3);
    return applyCap(
      { ...fb, overall_band_score: capped },
      3.0,
      "Answer was underdeveloped. Expand with reasons and examples for a higher band.",
    );
  }

  return fb;
};

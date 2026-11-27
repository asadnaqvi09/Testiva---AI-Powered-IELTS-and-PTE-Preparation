// This is a comment: Phase A — static pool only (no LLM). O(1) pick via index.
// UX: Feedback screen stays instant; mock Gemini quota reserved for Mock Submit.

const IELTS_SUGGESTIONS = Object.freeze([
  "The IELTS preparation content is very helpful. I would appreciate more full-length mock tests and real-time speaking evaluation.",
  "I really like the interactive Reading prep module, but it would be great to have more exercises for Matching Headings.",
  "The writing feedback is excellent, but please add an option to download the evaluation reports as PDF.",
  "Offline mode works well for me. A weekly study plan reminder would make daily practice easier.",
  "Speaking practice is useful. Adding sample band-9 model answers next to AI feedback would help a lot.",
]);

const PTE_SUGGESTIONS = Object.freeze([
  "PTE mock tests feel realistic. One free diagnostic test for new users would help us try the format first.",
  "The Speaking scoring is clear. More Retell Lecture practice items would improve readiness.",
  "I like the Writing tips. Please add a PDF download for evaluation reports after each mock.",
  "Community discussions help. Tagging posts by PTE skill (RST, SWT) would make browsing faster.",
  "Offline sync is solid. A dark-mode option for long evening study sessions would be great.",
]);

const GENERIC_SUGGESTIONS = Object.freeze([
  "Testiva is easy to navigate. More guided onboarding for first-time mock takers would reduce confusion.",
  "AI feedback after mocks is the best feature. Faster result notifications would improve the experience.",
]);

/**
 * Pick one template suggestion.
 * Time: O(1). Space: O(1) — frozen arrays shared across requests.
 */
export const pickStaticFeedbackSuggestion = (examType = "IELTS") => {
  const exam = String(examType || "IELTS").toUpperCase();
  const pool =
    exam === "PTE" ? PTE_SUGGESTIONS : exam === "IELTS" ? IELTS_SUGGESTIONS : GENERIC_SUGGESTIONS;
  const index = Math.floor(Math.random() * pool.length);
  return pool[index];
};

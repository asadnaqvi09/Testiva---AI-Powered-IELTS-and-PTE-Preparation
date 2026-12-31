import { GEMINI_MODEL_ID } from "../../../config/gemini.js";
import { GROQ_MODEL_ID, isGroqConfigured } from "../../../config/groq.js";
import { generateJsonFromPrompt } from "./gemini.helper.js";
import { generateJsonFromGroq } from "./groq.helper.js";

// Scoring ke liye Groq model (env se badal sakte ho, warna GROQ_MODEL)
const GROQ_SCORING_MODEL = process.env.GROQ_SCORING_MODEL || GROQ_MODEL_ID;

const errText = (err) => String(err?.message || err || "unknown error");

/**
 * Writing/Speaking scoring: pehle Gemini, fail ho to Groq.
 * Dono fail hon to error phenkta hai (fake band kabhi save nahi hota).
 * Result JSON mein _llm_provider aur _model_used lagte hain.
 */
export const generateScoringJson = async (prompt, { task = "scoring" } = {}) => {
  const groqReady = isGroqConfigured();
  let geminiErr;
  try {
    // Groq maujood ho to Gemini 429 par wait nahi karta, foran fallback
    const json = await generateJsonFromPrompt(prompt, undefined, {
      max429Waits: groqReady ? 0 : undefined,
    });
    json._llm_provider = "gemini";
    json._model_used = GEMINI_MODEL_ID;
    return json;
  } catch (err) {
    geminiErr = err;
    if (!groqReady) throw err;
    console.warn(
      `[LLM] Gemini failed for ${task}, switching to Groq: ${errText(err).slice(0, 200)}`,
    );
  }

  try {
    const json = await generateJsonFromGroq(prompt, 2, {
      model: GROQ_SCORING_MODEL,
      temperature: 0.3,
      maxTokens: 2000,
      reasoningEffort: "low",
    });
    json._llm_provider = "groq";
    json._model_used = `groq:${GROQ_SCORING_MODEL}`;
    console.log(`[LLM] ${task} scored by Groq (${GROQ_SCORING_MODEL})`);
    return json;
  } catch (groqErr) {
    throw new Error(
      `All AI providers failed for ${task}. Gemini: ${errText(geminiErr).slice(0, 150)} | Groq: ${errText(groqErr).slice(0, 150)}`,
    );
  }
};

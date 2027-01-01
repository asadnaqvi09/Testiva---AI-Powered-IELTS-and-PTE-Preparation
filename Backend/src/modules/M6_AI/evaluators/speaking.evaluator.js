import { GEMINI_MODEL_ID } from "../../../config/gemini.js";
import { generateJsonFromMultimodal } from "../utils/gemini.helper.js";
import { generateScoringJson } from "../utils/llmRouter.js";
import {
  speakingPromptTemplate,
  speakingAudioPromptTemplate,
} from "../prompts/speakingEvaluation.prompt.js";
import {
  fetchAudioInlinePart,
  processAudioToText,
} from "../processors (Input Cleaning)/speaking.processor.js";
import * as aiModel from "../models/ai.model.js";
import * as progressModel from "../../M4_Progress/models/progress.model.js";
import {
  sanitizeSpeakingFeedback,
  buildSpeakingFastPathFeedback,
  shouldUseSpeakingFastPath,
  isShortAnswerPrompt,
} from "../utils/speakingScoreSanitize.js";
import { transcribeWithGroq } from "../utils/groq.stt.js";
import { isGroqConfigured } from "../../../config/groq.js";

const persistSpeakingFeedback = async (userId, attemptId, feedbackJson, options = {}) => {
  // Mock sync uses per-question rows; skip shared ai_feedback wipe when aggregating.
  if (!options.skipScoreUpdate) {
    await aiModel.saveFeedback({
      attempt_id: attemptId,
      user_id: userId,
      overall_band_score: feedbackJson.overall_band_score,
      task_response_score: feedbackJson.fluency_coherence_score,
      coherence_cohesion_score: feedbackJson.fluency_coherence_score,
      lexical_resource_score: feedbackJson.lexical_resource_score,
      grammatical_range_score: feedbackJson.grammatical_range_score,
      detailed_analysis: JSON.stringify({
        pronunciation: feedbackJson.pronunciation_feedback,
        source: feedbackJson._eval_source || "text",
      }),
      improvement_suggestions: feedbackJson.improvement_tips,
      model_used:
        feedbackJson._fast_path
          ? "fast_path"
          : feedbackJson._model_used || GEMINI_MODEL_ID,
    });

    await progressModel.updateAttemptScores(attemptId, {
      overall_band_score: feedbackJson.overall_band_score,
      speaking_score: feedbackJson.overall_band_score,
      feedback: feedbackJson.improvement_tips || "Speaking evaluation complete.",
      status: "completed",
    });
    await progressModel.updateUserStats(userId);
    return aiModel.getFeedbackByAttempt(attemptId);
  }
  return feedbackJson;
};

const evaluateFromTranscript = async (transcriptionData) => {
  const prompt = speakingPromptTemplate(
    transcriptionData.transcribedText || "",
    transcriptionData.durationSeconds ?? 0,
    transcriptionData.questionText || transcriptionData.question_text || "",
    transcriptionData.cueCard || transcriptionData.cue_card || "",
    transcriptionData.examType || "IELTS",
  );
  // Gemini pehle, fail ho to Groq (daily quota / 429 / 503)
  const feedbackJson = await generateScoringJson(prompt, { task: "speaking" });
  feedbackJson._eval_source = "stt_text";
  return feedbackJson;
};

const evaluateFromAudio = async (audioUrl, transcriptionData) => {
  const inlinePart = await fetchAudioInlinePart(audioUrl);
  const prompt = speakingAudioPromptTemplate(
    transcriptionData.questionText || transcriptionData.question_text || "",
    transcriptionData.cueCard || transcriptionData.cue_card || "",
    transcriptionData.transcribedText || "",
    transcriptionData.examType || "IELTS",
  );
  const feedbackJson = await generateJsonFromMultimodal([
    inlinePart,
    { text: prompt },
  ]);
  feedbackJson._eval_source = "audio_native";
  return feedbackJson;
};

/**
 * Step 3: pehle Groq Whisper se transcript, phir text se scoring.
 * Groq fail ho to purana raasta (Gemini audio-native, phir Gemini STT) fallback hai.
 */
export const evaluateSpeakingTask = async (
  userId,
  attemptId,
  transcriptionData,
  isMultipartOptions = {},
) => {
  try {
    const data = { ...(transcriptionData || {}) };
    const audioUrl =
      data.audioUrl || data.audio_response_url || data.audio_url || null;

    // Answer Short Question mein 1-2 lafz ka jawab sahi hota hai (fast-path "too short" na lagaye)
    const sOpts = { shortAnswer: isShortAnswerPrompt(data.questionText) };

    // Fast-path when transcript already proves a non-answer (skip Gemini).
    const knownTranscript = String(data.transcribedText || "").trim();
    if (knownTranscript && shouldUseSpeakingFastPath(knownTranscript, sOpts)) {
      const fast = buildSpeakingFastPathFeedback(knownTranscript, sOpts);
      console.log(
        `[Speaking] fast_path reason=${fast._fast_path_reason} band=${fast.overall_band_score} attempt=${attemptId}`,
      );
      await persistSpeakingFeedback(
        userId,
        attemptId,
        fast,
        isMultipartOptions,
      );
      return fast;
    }

    // No audio and no usable speech → instant empty score.
    if (!audioUrl && shouldUseSpeakingFastPath(knownTranscript || "No speech detected", sOpts)) {
      const fast = buildSpeakingFastPathFeedback(
        knownTranscript || "No speech detected",
        sOpts,
      );
      await persistSpeakingFeedback(
        userId,
        attemptId,
        fast,
        isMultipartOptions,
      );
      return fast;
    }

    // Step 3: pehle Groq Whisper se transcript (tez aur free), phir text se scoring
    let textOnly = Boolean(isMultipartOptions.forceTextOnly);
    let sttSilent = false;
    if (audioUrl && !String(data.transcribedText || "").trim() && isGroqConfigured()) {
      try {
        const stt = await transcribeWithGroq(audioUrl);
        const words = (stt.text || "").split(/\s+/).filter(Boolean).length;
        console.log(
          `[Speaking] Groq STT ok attempt=${attemptId} words=${words} dur=${stt.durationSeconds} noSpeech=${stt.noSpeechProb} conf=${stt.confidence}`,
        );
        // silence / hallucination check: khali audio par Whisper "Thank you." jaisa text bana deta hai
        const veryShort = (stt.durationSeconds ?? 0) < 1.0;
        const highNoSpeech = (stt.noSpeechProb ?? 0) >= 0.6;
        const weakShort =
          words <= 4 &&
          ((stt.noSpeechProb ?? 0) >= 0.3 || (stt.confidence ?? 0) < -0.8);
        if (!stt.text || veryShort || highNoSpeech || weakShort) {
          sttSilent = true;
        } else {
          data.transcribedText = stt.text;
          data.durationSeconds = stt.durationSeconds ?? data.durationSeconds;
          textOnly = true; // transcript mil gaya, audio-native ki zaroorat nahi
        }
      } catch (sttErr) {
        // Groq fail hua to sirf warning, Gemini fallback chalega
        console.warn(
          "[Speaking] Groq STT failed, Gemini fallback:",
          sttErr?.message || sttErr,
        );
      }
    }

    // awaaz hi nahi thi: score mat do, user ko dobara record karne ko kaho
    if (sttSilent) {
      const noSpeech = {
        overall_band_score: 0,
        fluency_coherence_score: 0,
        lexical_resource_score: 0,
        grammatical_range_score: 0,
        pronunciation_feedback: "No speech detected.",
        improvement_tips: "No speech detected. Please re-record your answer.",
        transcribed_text: "",
        task_relevant: false,
        _eval_source: "no_speech",
        _no_speech: true,
      };
      console.log(`[Speaking] no_speech attempt=${attemptId}`);
      await persistSpeakingFeedback(
        userId,
        attemptId,
        noSpeech,
        isMultipartOptions,
      );
      return noSpeech;
    }

    let feedbackJson = null;
    if (audioUrl && !textOnly) {
      try {
        feedbackJson = await evaluateFromAudio(audioUrl, data);
      } catch (audioErr) {
        console.warn(
          "[Speaking] Audio-native eval failed, falling back to STT/text:",
          audioErr?.message || audioErr,
        );
      }
    }

    if (!feedbackJson) {
      const existing = String(data.transcribedText || "").trim();
      if (!existing && audioUrl) {
        try {
          const stt = await processAudioToText(audioUrl);
          data.transcribedText = stt.transcribedText || "No speech detected";
          data.durationSeconds =
            stt.durationSeconds ?? data.durationSeconds ?? 0;
        } catch (sttErr) {
          console.error(
            "[Speaking] STT fallback failed:",
            sttErr?.message || sttErr,
          );
          // Step 4: technical failure ko khamoshi mat samjho, error phenko
          // taake fake band 1 save na ho
          throw new Error(`STT_UNAVAILABLE: ${sttErr?.message || sttErr}`);
        }
      }
      if (!String(data.transcribedText || "").trim()) {
        data.transcribedText = "No speech detected";
      }

      // After STT: skip Gemini if transcript is empty / placeholder / tiny.
      if (shouldUseSpeakingFastPath(data.transcribedText, sOpts)) {
        const fast = buildSpeakingFastPathFeedback(data.transcribedText, sOpts);
        console.log(
          `[Speaking] fast_path after STT reason=${fast._fast_path_reason} attempt=${attemptId}`,
        );
        await persistSpeakingFeedback(
          userId,
          attemptId,
          fast,
          isMultipartOptions,
        );
        return fast;
      }

      feedbackJson = await evaluateFromTranscript(data);
    }

    // Prefer model transcript; fall back to STT / input text for sanitizer.
    if (!feedbackJson.transcribed_text) {
      feedbackJson.transcribed_text = data.transcribedText || "";
    }
    feedbackJson = sanitizeSpeakingFeedback(
      feedbackJson,
      data.transcribedText || "",
      sOpts,
    );

    await persistSpeakingFeedback(
      userId,
      attemptId,
      feedbackJson,
      isMultipartOptions,
    );
    // Return sanitized JSON so callers persist accurate per-question bands.
    return feedbackJson;
  } catch (error) {
    console.error("Speaking Evaluation Error:", error);
    throw new Error("AI Speaking evaluation failed");
  }
};
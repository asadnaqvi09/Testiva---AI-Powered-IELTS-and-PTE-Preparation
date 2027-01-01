import { GEMINI_MODEL_ID } from "../../../config/gemini.js";
import { generateScoringJson } from "../utils/llmRouter.js";
import { writingPrompt } from "../prompts/writingEvaluation.prompt.js";
import * as aiModel from "../models/ai.model.js";
import * as progressModel from "../../M4_Progress/models/progress.model.js";
import { processWritingResponse } from "../processors (Input Cleaning)/writing.processor.js";
import { scoreWritingFromModel } from "./writing.logic.js";
import {
  buildWritingFastPathScore,
  shouldUseWritingFastPath,
  resolveMinWords,
} from "../utils/writingScoreSanitize.js";

export { scoreWritingFromModel };

const persistWritingScore = async (
  userId,
  attemptId,
  scored,
  isMultipartOptions = {},
) => {
  const detailed = scored.detailed_analysis ?? {};
  const modelUsed = scored._fast_path
    ? "fast_path"
    : scored._model_used || GEMINI_MODEL_ID;

  // Mock sync (skipScoreUpdate) stores per-question feedback on user_responses;
  // avoid wiping shared ai_feedback rows for multi-task attempts.
  if (!isMultipartOptions.skipScoreUpdate) {
    await aiModel.saveFeedback({
      attempt_id: attemptId,
      user_id: userId,
      overall_band_score: scored.overall_band_score,
      task_response_score: scored.task_response_score,
      coherence_cohesion_score: scored.coherence_cohesion_score,
      lexical_resource_score: scored.lexical_resource_score,
      grammatical_range_score: scored.grammatical_range_score,
      detailed_analysis:
        typeof detailed === "string" ? detailed : JSON.stringify(detailed),
      improvement_suggestions: scored.improvement_suggestions,
      model_used: modelUsed,
    });

    const fbText = [scored.improvement_suggestions, scored.overall_comment]
      .filter(Boolean)
      .join("\n");
    await progressModel.updateAttemptScores(attemptId, {
      overall_band_score: scored.overall_band_score,
      writing_score: scored.overall_band_score,
      feedback: fbText || "Writing evaluation complete.",
      status: "completed",
    });
    await progressModel.updateUserStats(userId);
  }

  return {
    ...(scored || {}),
    overall_band_score: scored.overall_band_score,
    improvement_suggestions: scored.improvement_suggestions,
    detailed_analysis: detailed,
  };
};

export const evaluateWriting = async (
  userId,
  attemptId,
  testType,
  questionText,
  studentResponse,
  isMultipartOptions = {},
) => {
  try {
    let rawText = studentResponse;
    if (rawText && typeof rawText === "object") {
      rawText = rawText.text_essay || rawText.text || rawText.essay || "";
    }
    rawText = typeof rawText === "string" ? rawText : "";

    // Task ki apni word-limit (min_words ya question text se) fast-path ko task-aware banati hai
    const taskMinWords = resolveMinWords(questionText, isMultipartOptions.minWords);
    const fastOpts = { minWords: taskMinWords };

    // Fast-path: skip Gemini for empty / gibberish / tiny answers.
    if (shouldUseWritingFastPath(rawText, fastOpts)) {
      const scored = buildWritingFastPathScore(rawText, testType, fastOpts);
      console.log(
        `[Writing] fast_path reason=${scored._fast_path_reason} band=${scored.overall_band_score} attempt=${attemptId}`,
      );
      return await persistWritingScore(
        userId,
        attemptId,
        scored,
        isMultipartOptions,
      );
    }

    const { processedText, wordCount } = processWritingResponse(studentResponse);
    const prompt = writingPrompt(
      `${testType || "IELTS"} Writing`,
      questionText,
      processedText,
      testType,
    );
    // Gemini pehle, fail ho to Groq (daily quota / 429 / 503)
    const modelJson = await generateScoringJson(prompt, { task: "writing" });
    const scored = scoreWritingFromModel(modelJson, {
      examType: testType,
      wordCount,
      minWords: isMultipartOptions.minWords || 0,
    });
    scored._model_used = modelJson._model_used;

    return await persistWritingScore(
      userId,
      attemptId,
      scored,
      isMultipartOptions,
    );
  } catch (error) {
    console.error("Writing Evaluation Error:", error);
    if (!isMultipartOptions.skipScoreUpdate) {
      await progressModel
        .updateAttemptScores(attemptId, {
          status: "completed", // attempt_status_enum has no "failed"; a stuck in_progress row blocks the next submit
          feedback: "AI Evaluation failed. Please contact support.",
        })
        .catch((err) =>
          console.error("Finalize Error during AI failure:", err),
        );
    }
    throw new Error(`AI Evaluation Failed: ${error.message}`);
  }
};

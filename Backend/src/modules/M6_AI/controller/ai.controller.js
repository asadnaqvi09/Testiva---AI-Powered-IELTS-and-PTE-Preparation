import * as aiService from "../services/ai.service.js";
import * as progressModel from "../../M4_Progress/models/progress.model.js";
import { getModuleFocusRecommendation } from "../services/performanceInsight.service.js";
import { pickStaticFeedbackSuggestion } from "../data/feedbackSuggestions.js";
import { processAudioToText } from "../processors (Input Cleaning)/speaking.processor.js";
import { tryConsumeMockAiSlot } from "../services/mockAiBudget.service.js";
import { getShowcaseFlags } from "../../../config/showcase.js";

export const evaluateSubmission = async (req, res) => {
  try {
    const { attempt_id, test_type, module_type, question_text, student_response } = req.body;
    const userId = req.user.id;
    if (!attempt_id || !student_response) {
      return res.status(400).json({
        success: false,
        message: "Missing required fields: attempt_id and student_response are mandatory.",
      });
    }
    const att = await progressModel.getAttemptById(attempt_id);
    if (!att || att.user_id !== userId) {
      return res.status(403).json({ success: false, message: "Invalid attempt" });
    }
    // This is a comment: Phase B — direct evaluate shares the same daily mock Gemini budget
    const budget = await tryConsumeMockAiSlot(userId);
    if (!budget.allowed) {
      return res.status(429).json({
        success: false,
        message: "Daily mock AI budget reached. Try again tomorrow or raise MOCK_AI_MAX_PER_DAY.",
        data: { mock_ai: budget },
      });
    }
    const feedback = await aiService.processEvaluation(
      userId,
      attempt_id,
      test_type || "IELTS",
      module_type || "writing",
      { question_text, student_response },
    );
    return res.status(200).json({
      success: true,
      message: "AI Evaluation completed successfully",
      data: feedback,
      mock_ai: { remaining: budget.remaining, limit: budget.limit },
    });
  } catch (error) {
    console.error("AI Controller Error:", error);
    return res.status(500).json({
      success: false,
      message: error.message || "An unexpected error occurred during AI evaluation",
    });
  }
};

export const evaluateSpeaking = async (req, res) => {
  try {
    const userId = req.user.id;
    const { attempt_id, transcribedText, durationSeconds, audio_url } = req.body;
    if (!attempt_id || (!transcribedText && !audio_url)) {
      return res.status(400).json({
        success: false,
        message: "attempt_id and either transcribedText or audio_url are required",
      });
    }
    const att = await progressModel.getAttemptById(attempt_id);
    if (!att || att.user_id !== userId) {
      return res.status(403).json({ success: false, message: "Invalid attempt" });
    }
    const budget = await tryConsumeMockAiSlot(userId);
    if (!budget.allowed) {
      return res.status(429).json({
        success: false,
        message: "Daily mock AI budget reached. Try again tomorrow or raise MOCK_AI_MAX_PER_DAY.",
        data: { mock_ai: budget },
      });
    }

    let finalTranscript = transcribedText;
    let finalDuration = durationSeconds;
    let sttMeta = null;

    if ((!finalTranscript || !String(finalTranscript).trim()) && audio_url) {
      sttMeta = await processAudioToText(audio_url);
      finalTranscript = sttMeta.transcribedText;
      finalDuration = finalDuration ?? sttMeta.durationSeconds;
    }

    if (!finalTranscript || !String(finalTranscript).trim()) {
      return res.status(400).json({
        success: false,
        message: "No speech could be transcribed from the provided audio",
      });
    }

    const responses = await progressModel.getAttemptResponses(attempt_id);
    const speaking = responses.find((r) => {
      const qt = (r.question_type || "").toLowerCase();
      const sub = (r.sub_question_type || "").toLowerCase();
      return qt === "speaking" || ["part_1", "part_2", "part_3"].includes(sub);
    });
    let content = speaking?.content;
    if (typeof content === "string") {
      try {
        content = JSON.parse(content);
      } catch {
        content = {};
      }
    }
    if (!content || typeof content !== "object") content = {};

    const data = await aiService.processEvaluation(userId, attempt_id, "IELTS", "speaking", {
      transcribedText: finalTranscript,
      durationSeconds: finalDuration,
      questionText: speaking?.question_text || "",
      cueCard: content.cue_card || content.cueCard || "",
    });
    return res.status(200).json({
      success: true,
      data,
      mock_ai: { remaining: budget.remaining, limit: budget.limit },
      stt: sttMeta
        ? {
            transcribedText: sttMeta.transcribedText,
            confidence: sttMeta.confidence,
            durationSeconds: sttMeta.durationSeconds,
            model_used: sttMeta.model_used,
          }
        : undefined,
    });
  } catch (error) {
    console.error("AI Speaking Controller Error:", error);
    return res.status(500).json({ success: false, message: error.message || "Speaking evaluation failed" });
  }
};

export const patchResponseAiFeedback = async (req, res) => {
  try {
    const { attempt_id, question_id, text } = req.body;
    if (!attempt_id || !question_id || text === undefined) {
      return res.status(400).json({ success: false, message: "attempt_id, question_id, text required" });
    }
    const att = await progressModel.getAttemptById(attempt_id);
    if (!att || att.user_id !== req.user.id) {
      return res.status(403).json({ success: false, message: "Invalid attempt" });
    }
    const row = await progressModel.updateResponseAiFeedback(attempt_id, question_id, String(text));
    if (!row) return res.status(404).json({ success: false, message: "Response row not found" });
    return res.status(200).json({ success: true, data: row });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message || "Error" });
  }
};

export const getAiRecommendation = async (req, res) => {
  try {
    const examType = (req.query.exam_type || "IELTS").toUpperCase();
    // This is a comment: Phase A/B — Groq→SQL (showcase forces SQL); Redis cache O(1) remounts
    const { showcase } = getShowcaseFlags();
    const recommendation = await getModuleFocusRecommendation(req.user.id, examType);
    const tip =
      recommendation?.tip ||
      recommendation?.recommendation ||
      recommendation?.message ||
      "";
    const source = recommendation?.source || "sql_fallback";
    return res.status(200).json({
      success: true,
      data: {
        tip,
        focus_module: recommendation?.focus_module || recommendation?.module || null,
        confidence: recommendation?.confidence ?? null,
        source,
        cached: Boolean(recommendation?.cached),
        showcase,
        ...recommendation,
      },
      // This is a comment: legacy top-level fields for older Flutter clients
      ...recommendation,
      tip,
      source,
      showcase,
    });
  } catch (error) {
    console.error("AI recommendation error:", error);
    return res.status(500).json({
      success: false,
      message: error.message,
      data: {
        tip: "Keep a steady practice routine across all four skills this week.",
        source: "sql_fallback",
      },
    });
  }
};

export const getAiFeedbackSuggestion = async (req, res) => {
  try {
    const examType = (req.query.exam_type || req.user?.preference || "IELTS").toUpperCase();
    // This is a comment: Phase A — static templates only; zero LLM tokens (O(1) pick)
    const suggestion = pickStaticFeedbackSuggestion(examType);
    return res.status(200).json({
      success: true,
      suggestion,
      source: "static_pool",
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
};

// AI moderation preview endpoint (flow exists for demos / future admin tooling).
// Admin Community UI does NOT call this — human flag/delete stays the live path.
// Student post/comment create already runs moderatePost / moderateComment automatically.
export const previewCommunityModeration = async (req, res) => {
  try {
    const { title = "", content = "", kind = "post" } = req.body || {};
    if (!String(content).trim()) {
      return res.status(400).json({ success: false, message: "content is required" });
    }

    const { moderatePost, moderateComment } = await import("../services/moderation.service.js");
    const result =
      kind === "comment"
        ? await moderateComment({ content })
        : await moderatePost({ title, content });

    return res.status(200).json({
      success: true,
      applied: false,
      message: "Preview only — result was not persisted",
      data: result,
    });
  } catch (error) {
    console.error("previewCommunityModeration:", error);
    return res.status(500).json({ success: false, message: error.message || "Moderation preview failed" });
  }
};

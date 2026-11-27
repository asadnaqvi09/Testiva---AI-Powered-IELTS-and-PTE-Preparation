import express from "express";
import { authenticate } from "../../../middleware/auth.middleware.js";
import { authorizeRoles } from "../../../middleware/role.middleware.js";
import {
  aiLimiter,
  recommendationLimiter,
  feedbackSuggestionLimiter,
} from "../../../middleware/rateLimiter.middleware.js";
import * as aiController from "../controller/ai.controller.js";

const router = express.Router();

// This is a comment: Mock Submit lane — Gemini (core product); keep aiLimiter tight
router.post("/evaluate/writing", aiLimiter, authenticate, aiController.evaluateSubmission);
router.post("/evaluate/speaking", aiLimiter, authenticate, aiController.evaluateSpeaking);
router.post("/response-feedback", aiLimiter, authenticate, aiController.patchResponseAiFeedback);

// This is a comment: Phase A tips — Groq/SQL + static; separate limiters so mock quota stays free
router.get(
  "/recommendation",
  recommendationLimiter,
  authenticate,
  aiController.getAiRecommendation
);
router.get(
  "/feedback-suggestion",
  feedbackSuggestionLimiter,
  authenticate,
  aiController.getAiFeedbackSuggestion
);

// This is a comment: Admin assist only; live community create uses local filter unless env enabled
router.post(
  "/moderate/preview",
  aiLimiter,
  authenticate,
  authorizeRoles("admin"),
  aiController.previewCommunityModeration
);

export default router;

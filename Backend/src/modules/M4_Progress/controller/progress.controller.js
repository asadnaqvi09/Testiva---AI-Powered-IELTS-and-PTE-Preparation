import pool from "../../../config/db.js";
import cloudinary from "../../../config/cloudinary.js";
import * as progressModel from "../models/progress.model.js";
import { addSyncJob } from "../../M5_Offline/sync.queue.js";
import { submitFullTestSchema } from "../validator/progress.validator.js";
import { cacheDelByPrefix } from "../../../utils/redisCache.js";
import { computeAttemptBandScores, sumMarks, bandToCefr, bandToPteScore } from "../../../utils/bandScore.js";
import { evaluateReadingSection } from "../../M6_AI/evaluators/reading.evaluator.js";
import { evaluateListeningSection } from "../../M6_AI/evaluators/listening.evaluator.js";
import { tryConsumeMockAiSlot } from "../../M6_AI/services/mockAiBudget.service.js";
import { getUserHistoricalResults } from "../../M1_Identity/user.model.js";

/** Authenticated student upload for speaking mock audio → Cloudinary URL. */
export const uploadSpeakingAudio = async (req, res) => {
  try {
    if (!req.file?.buffer) {
      return res.status(400).json({ success: false, message: "file required" });
    }
    const mime = req.file.mimetype || "";
    const name = req.file.originalname || "";
    const looksAudio =
      mime.startsWith("audio/") ||
      mime === "application/octet-stream" ||
      /\.(mp3|wav|m4a|mp4|aac|ogg|webm|flac)$/i.test(name);
    if (!looksAudio) {
      return res.status(400).json({ success: false, message: "Audio file required" });
    }
    const folder = "testiva/speaking-responses";
    const result = await new Promise((resolve, reject) => {
      const stream = cloudinary.uploader.upload_stream(
        {
          folder,
          resource_type: "video",
          use_filename: true,
        },
        (err, r) => (err ? reject(err) : resolve(r)),
      );
      stream.end(req.file.buffer);
    });
    return res.status(201).json({
      success: true,
      data: { url: result.secure_url, public_id: result.public_id },
    });
  } catch (error) {
    console.error("uploadSpeakingAudio:", error);
    // clean and optimized code — surface missing Cloudinary keys clearly
    const raw = error.message || "Upload failed";
    const missingKey =
      /api_key|api_secret|cloud_name|Must supply/i.test(raw)
        ? "Cloudinary key missing or invalid in Backend .env"
        : raw;
    return res.status(500).json({ success: false, message: missingKey });
  }
};

async function bustUserTestCaches(userId) {
  await cacheDelByPrefix(`test:mobile:${userId}:`);
}

export const submitTest = async (req, res) => {
  const userId = req.user.id;
  try {
    const { error, value } = submitFullTestSchema.validate(req.body);
    if (error) return res.status(400).json({ success: false, message: error.details[0].message });
    const qIds = [...new Set(value.responses.map((r) => r.question_id))];
    const owned = await pool.query(
      `SELECT COUNT(*)::INT AS n FROM questions q
       JOIN test_sections s ON s.id = q.section_id
       WHERE s.test_id = $1::uuid AND q.id = ANY($2::uuid[])`,
      [value.test_id, qIds],
    );
    if (owned.rows[0].n !== qIds.length) {
      return res.status(400).json({ success: false, message: "Responses contain questions that do not belong to this test" });
    }
    if (value.is_offline) {
      // Plan 5: durable attempt row + real attempt_id (avoids uploaded limbo)
      const dedupeKey = `${userId}:${value.test_id}:${new Date(value.client_started_at).toISOString()}`;
      let existing = await progressModel.findAttemptByClientStart(
        userId,
        value.test_id,
        value.client_started_at,
      );
      if (existing?.sync_status === "synced") {
        return res.status(200).json({
          success: true,
          message: "Offline attempt already synced",
          data: {
            status: "synced",
            attempt_id: existing.id,
            attemptId: existing.id,
            test_id: value.test_id,
            client_started_at: value.client_started_at,
            dedupe_key: dedupeKey,
            next_poll_after_ms: null,
            poll_url: `/api/v1/progress/result/${existing.id}`,
          },
        });
      }

      let attemptId = existing?.id || null;
      if (!attemptId) {
        const client = await pool.connect();
        try {
          await client.query("BEGIN");
          const attempt = await progressModel.startNewAttempt(
            {
              user_id: userId,
              test_id: value.test_id,
              client_started_at: value.client_started_at,
              is_offline: true,
              allowParallelOffline: true,
            },
            client,
          );
          attemptId = attempt.id;
          for (const resp of value.responses) {
            await progressModel.saveUserResponse(
              {
                attempt_id: attemptId,
                question_id: resp.question_id,
                user_answer: resp.user_answer,
                audio_response_url: resp.audio_response_url ?? resp.audio_url ?? null,
                time_spent_seconds: resp.time_spent_seconds ?? resp.time_taken_seconds ?? 0,
                word_count: resp.word_count ?? 0,
                client_created_at: resp.client_created_at || new Date(),
              },
              client,
            );
          }
          const scoreMeta = await progressModel.getAttemptScoreMeta(attemptId, client);
          const gradedResponses = await progressModel.getAttemptResponses(attemptId, client);
          const computed = computeAttemptBandScores(gradedResponses, {
            examType: scoreMeta.exam_type,
            testCategory: scoreMeta.test_category,
          });
          await progressModel.finalizeAttempt(
            attemptId,
            {
              overall_band_score: computed.overall_band_score,
              reading_score: computed.reading_score,
              listening_score: computed.listening_score,
              writing_score: 0,
              speaking_score: 0,
              feedback: "Offline data received. Running AI evaluators…",
              client_completed_at: value.client_completed_at,
              status: "in_progress",
              sync_status: "pending",
            },
            client,
          );
          await client.query("COMMIT");
        } catch (err) {
          await client.query("ROLLBACK");
          // Race: another sync created the same client_started_at row
          existing = await progressModel.findAttemptByClientStart(
            userId,
            value.test_id,
            value.client_started_at,
          );
          if (!existing) throw err;
          attemptId = existing.id;
        } finally {
          client.release();
        }
      }

      const budget = await tryConsumeMockAiSlot(userId);
      const job = await addSyncJob({
        userId,
        attemptId,
        testData: value,
        isOnlineAsyncHook: true,
        mockAiAllowed: budget.allowed,
      });
      await bustUserTestCaches(userId);
      return res.status(202).json({
        success: true,
        message: "Offline data queued for sync",
        data: {
          status: "queued",
          attempt_id: attemptId,
          attemptId,
          job_id: job?.id != null ? String(job.id) : null,
          test_id: value.test_id,
          client_started_at: value.client_started_at,
          dedupe_key: dedupeKey,
          next_poll_after_ms: 4000,
          poll_url: `/api/v1/progress/result/${attemptId}`,
        },
      });
    }

    // clean and optimized code — AI queue by question type (not word-count heuristic)
    const hasAudio = value.responses.some(
      (resp) => Boolean(resp.audio_response_url || resp.audio_url),
    );
    const hasAiQuestions = await progressModel.responsesNeedAiEvaluation(
      value.responses.map((r) => r.question_id),
    );
    const hasSubjectiveSection = hasAudio || hasAiQuestions;

    const client = await pool.connect();
    try {
      await client.query("BEGIN");
      const attempt = await progressModel.startNewAttempt(
        {
          user_id: userId,
          test_id: value.test_id,
          client_started_at: value.client_started_at,
          is_offline: false,
        },
        client,
      );
      const attemptId = attempt.id;
      for (const resp of value.responses) {
        await progressModel.saveUserResponse(
          {
            attempt_id: attemptId,
            question_id: resp.question_id,
            user_answer: resp.user_answer,
            audio_response_url: resp.audio_response_url ?? resp.audio_url ?? null,
            time_spent_seconds: resp.time_spent_seconds ?? resp.time_taken_seconds ?? 0,
            word_count: resp.word_count ?? 0,
            client_created_at: resp.client_created_at || new Date(),
          },
          client,
        );
      }

      const scoreMeta = await progressModel.getAttemptScoreMeta(attemptId, client);
      const gradedResponses = await progressModel.getAttemptResponses(attemptId, client);
      const computed = computeAttemptBandScores(gradedResponses, {
        examType: scoreMeta.exam_type,
        testCategory: scoreMeta.test_category,
      });

      let finalStatus = "completed";
      let finalSyncStatus = "synced";
      // Scores are server-graded only; client-sent *_score fields are ignored (forgeable).
      let writingScore = computed.writing_score;
      let speakingScore = computed.speaking_score;
      let readingScore = computed.reading_score;
      let listeningScore = computed.listening_score;
      let overallBand = computed.overall_band_score;
      let globalFeedback = value.feedback ?? "Evaluation completed.";
      if (hasSubjectiveSection) {
        // attempt_status_enum: in_progress | completed | synced — "pending" is sync_status only
        finalStatus = "in_progress";
        finalSyncStatus = "pending";
        writingScore = 0;
        speakingScore = 0;
        overallBand = 0;
        globalFeedback = "Your subjective answers are being evaluated by Testiva AI Engine.";
      }

      await progressModel.finalizeAttempt(
        attemptId,
        {
          overall_band_score: overallBand,
          reading_score: readingScore,
          listening_score: listeningScore,
          writing_score: writingScore,
          speaking_score: speakingScore,
          feedback: globalFeedback,
          client_completed_at: value.client_completed_at,
          status: finalStatus,
          sync_status: finalSyncStatus,
        },
        client,
      );
      await client.query("COMMIT");
      await bustUserTestCaches(userId);
      if (hasSubjectiveSection) {
        // This is a comment: Phase B — O(1) Redis slot; W/S Gemini only if allowed (R/L always scored)
        const budget = await tryConsumeMockAiSlot(userId);
        await addSyncJob({
          userId,
          attemptId,
          testData: value,
          isOnlineAsyncHook: true,
          mockAiAllowed: budget.allowed,
        });
        return res.status(202).json({
          success: true,
          message: budget.allowed
            ? "Test content captured. Writing/Speaking evaluation has been delegated to background AI pipelines."
            : "Test saved. Daily mock AI budget reached — Reading/Listening will score; Writing/Speaking AI skipped.",
          data: {
            attempt_id: attemptId,
            attemptId,
            status: "pending",
            next_poll_after_ms: 4000,
            poll_url: `/api/v1/progress/result/${attemptId}`,
            mock_ai: {
              allowed: budget.allowed,
              remaining: budget.remaining,
              limit: budget.limit,
              reason: budget.reason,
            },
          },
        });
      }
      return res.status(201).json({
        success: true,
        message: "Test submitted successfully.",
        data: {
          attempt_id: attemptId,
          attemptId,
          status: "completed",
        },
      });

    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message || "Submission failed" });
  }
};

export const getMyStats = async (req, res) => {
  try {
    const stats = await progressModel.getUserStats(req.user.id);
    // This is a comment: always expose named skill keys for client caches
    const base = stats && typeof stats === "object" ? stats : {};
    const data = {
      ...base,
      listening: base.listening_avg ?? base.listening ?? null,
      reading: base.reading_avg ?? base.reading ?? null,
      writing: base.writing_avg ?? base.writing ?? null,
      speaking: base.speaking_avg ?? base.speaking ?? null,
      total_tests_taken: base.total_tests_taken ?? 0,
      average_band_score: base.average_band_score ?? 0,
    };
    res.status(200).json({ success: true, data });
  } catch (error) {
    res.status(500).json({ success: false, message: "Error fetching stats" });
  }
};

/** All Tests backup history — same shape as GET /user/results (authenticate-only). */
export const getMyAttempts = async (req, res) => {
  try {
    const results = await getUserHistoricalResults(req.user.id);
    return res.status(200).json({ success: true, data: results });
  } catch (error) {
    return res
      .status(500)
      .json({ success: false, message: "Error fetching attempts" });
  }
};

export const getTestResult = async (req, res) => {
  const { attempt_id } = req.params;
  const userId = req.user.id;
  try {
    const attempt = await progressModel.getFullAttemptDetail(attempt_id);
    if (!attempt) return res.status(404).json({ success: false, message: "Result not found" });
    // This is a comment: admin may inspect any attempt (Attempt Inspector)
    if (attempt.user_id !== userId && req.user.role !== "admin") {
      return res.status(403).json({ success: false, message: "Unauthorized" });
    }
    const responses = await progressModel.getAttemptResponses(attempt_id);
    const total = responses.length;
    // Objective-only stats — writing/speaking keep is_correct null until AI finishes
    const graded = responses.filter((r) => r.is_correct !== null && r.is_correct !== undefined);
    const correct = graded.filter((r) => r.is_correct === true).length;
    const incorrect = graded.filter((r) => r.is_correct === false).length;
    const objectiveTotal = graded.length;
    const { marks_obtained, total_marks } = sumMarks(responses);
    const examType = attempt.test_type || "IELTS";
    const readingEval = evaluateReadingSection(responses, examType);
    const listeningEval = evaluateListeningSection(responses, examType);
    const writingCount = responses.filter((r) => (r.section_type || "").toLowerCase() === "writing").length;
    const speakingCount = responses.filter((r) => (r.section_type || "").toLowerCase() === "speaking").length;
    const pending =
      attempt.sync_status === "pending" || attempt.status === "in_progress";
    res.status(200).json({
      success: true,
      data: {
        schema_version: 1,
        next_poll_after_ms: pending ? 4000 : null,
        // PTE: app 10-90 "estimated score" dikhaye; IELTS: band (0-9)
        score_scale: String(examType).toUpperCase() === "PTE" ? "10-90" : "0-9",
        pte_scores:
          String(examType).toUpperCase() === "PTE"
            ? {
                overall: bandToPteScore(attempt.overall_band_score),
                reading: bandToPteScore(attempt.reading_score),
                listening: bandToPteScore(attempt.listening_score),
                writing: bandToPteScore(attempt.writing_score),
                speaking: bandToPteScore(attempt.speaking_score),
              }
            : null,
        main_info: {
          test_title: attempt.test_title,
          test_type: attempt.test_type,
          band_score: attempt.overall_band_score ?? 0,
          cefr_level: bandToCefr(attempt.overall_band_score ?? 0, examType),
          status: attempt.status,
        },
        stats: {
          total_questions: total,
          correct_answers: correct,
          incorrect_answers: incorrect,
          objective_total: objectiveTotal,
          accuracy:
            objectiveTotal > 0
              ? ((correct / objectiveTotal) * 100).toFixed(1) + "%"
              : "0%",
          marks_obtained,
          total_marks,
        },
        scores_breakdown: {
          reading: attempt.reading_score ?? 0,
          listening: attempt.listening_score ?? 0,
          writing: attempt.writing_score ?? 0,
          speaking: attempt.speaking_score ?? 0,
        },
        module_stats: {
          reading: {
            band: attempt.reading_score ?? 0,
            cefr: bandToCefr(attempt.reading_score ?? 0, examType),
            correct: readingEval.correct,
            total: readingEval.total,
          },
          listening: {
            band: attempt.listening_score ?? 0,
            cefr: bandToCefr(attempt.listening_score ?? 0, examType),
            correct: listeningEval.correct,
            total: listeningEval.total,
          },
          writing: {
            band: attempt.writing_score ?? 0,
            cefr: bandToCefr(attempt.writing_score ?? 0, examType),
            count: writingCount,
            pending: pending && writingCount > 0,
          },
          speaking: {
            band: attempt.speaking_score ?? 0,
            cefr: bandToCefr(attempt.speaking_score ?? 0, examType),
            count: speakingCount,
            pending: pending && speakingCount > 0,
          },
        },
        ai_analysis: {
          feedback: attempt.feedback,
          detailed_analysis: attempt.detailed_analysis,
          improvement_suggestions: attempt.improvement_suggestions,
        },
        review: responses.map((r) => ({
          q_no: r.order_number,
          question: r.question_text,
          type: r.question_type,
          sub_type: r.sub_question_type,
          section_type: r.section_type,
          your_answer: r.user_answer,
          audio_response_url: r.audio_response_url ?? null,
          correct_answer: r.correct_answer,
          is_correct: r.is_correct,
          marks: r.marks_obtained,
          ai_feedback_per_question: r.ai_feedback_per_question,
          word_limit_instruction: r.word_limit_instruction,
        })),
      },
    });
  } catch (error) {
    res.status(500).json({ success: false, message: "Error fetching result" });
  }
};
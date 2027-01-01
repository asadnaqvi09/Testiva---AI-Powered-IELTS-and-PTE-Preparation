import { syncQueue } from "./sync.queue.js";
import * as Progress from "../M4_Progress/models/progress.model.js";
import pool from "../../config/db.js";
import { cacheDelByPrefix } from "../../utils/redisCache.js";
import { computeAttemptBandScores, aggregateWritingBand } from "../../utils/bandScore.js";
import { evaluateReadingSection } from "../M6_AI/evaluators/reading.evaluator.js";
import { evaluateListeningSection } from "../M6_AI/evaluators/listening.evaluator.js";
import * as writingEvaluation from "../M6_AI/evaluators/writing.evaluator.js";
import { isUnscoredSpeakingPrompt } from "../M6_AI/utils/speakingScoreSanitize.js";
import * as speakingEvaluation from "../M6_AI/evaluators/speaking.evaluator.js";
import {
  tryConsumeMockAiSlot,
  MOCK_AI_SKIP_FEEDBACK,
} from "../M6_AI/services/mockAiBudget.service.js";
import { getSocketServer } from "../../config/socket.js";
import { handleTestResultSyncedNotification } from "../M9_Notification/engine/notification.engine.js";

// Step 5: ek waqt mein limited tasks chalao (rate limit se bachne ke liye)
const runWithLimit = async (items, limit, worker) => {
  let next = 0;
  const runners = Array.from(
    { length: Math.min(limit, items.length) },
    async () => {
      while (next < items.length) {
        const item = items[next++];
        await worker(item);
      }
    },
  );
  await Promise.all(runners);
};

// Kitne speaking sawal ek saath (env SPEAKING_AI_CONCURRENCY se badal sakte ho)
const SPEAKING_CONCURRENCY = Number(process.env.SPEAKING_AI_CONCURRENCY) || 2;

// Normalize AI feedback fields (array | object | string)
const formatFeedbackText = (value) => {
  if (value == null) return "";
  if (Array.isArray(value)) return value.map(String).filter(Boolean).join(" ");
  if (typeof value === "object") {
    try {
      return JSON.stringify(value);
    } catch {
      return String(value);
    }
  }
  return String(value).trim();
};

const speakingPromptContext = (resp) => {
  let content = resp.content;
  if (typeof content === "string") {
    try {
      content = JSON.parse(content);
    } catch {
      content = {};
    }
  }
  if (!content || typeof content !== "object") content = {};
  return {
    questionText: resp.question_text || "",
    cueCard: content.cue_card || content.cueCard || "",
  };
};

/** Pass audio URL + any client transcript; STT runs inside speaking.evaluator fallback. */
const resolveSpeakingInput = (resp) => {
  const existing =
    resp.user_answer?.transcribed_text ||
    (typeof resp.user_answer === "string" ? resp.user_answer : "") ||
    "";
  return {
    transcribedText: String(existing).trim(),
    durationSeconds: resp.time_spent_seconds || 0,
    audioUrl: resp.audio_response_url || null,
    ...speakingPromptContext(resp),
  };
};

syncQueue.process(async (job) => {
  const userId = job.data.userId || job.data.userID;
  const testData = job.data.testData;
  const isOnlineAsyncHook = job.data.isOnlineAsyncHook || false;
  let attemptId = job.data.attemptId || null;
  const client = await pool.connect();
  let released = false;
  const releaseClient = () => {
    if (!released) {
      released = true;
      client.release();
    }
  };
  try {
    // Plan 5: second-precision match + row lock to avoid duplicate offline creates
    await client.query("BEGIN");
    const checkQuery = `
      SELECT id, status, sync_status 
      FROM test_attempts 
      WHERE user_id = $1::uuid 
        AND test_id = $2::uuid 
        AND date_trunc('second', client_started_at) = date_trunc('second', $3::timestamptz)
      ORDER BY created_at DESC
      LIMIT 1
      FOR UPDATE
    `;
    const existingAttemptCheck = await client.query(checkQuery, [
      userId, 
      testData.test_id, 
      testData.client_started_at
    ]);
    let attemptRecord = existingAttemptCheck.rows[0];
    if (attemptRecord && attemptRecord.sync_status === 'synced') {
      await client.query("COMMIT");
      console.log(`[IDEMPOTENCY ALERT]: Attempt ${attemptRecord.id} already processed and synced. Skipping duplicate worker processing.`);
      releaseClient();
      return { success: true, attemptId: attemptRecord.id, status: "already_synced" };
    }
    if (!attemptRecord && !isOnlineAsyncHook) {
      const attempt = await Progress.startNewAttempt(
        {
          user_id: userId,
          test_id: testData.test_id,
          client_started_at: testData.client_started_at,
          is_offline: true,
          allowParallelOffline: true,
        },
        client,
      );
      attemptId = attempt.id;
      for (const resp of testData.responses) {
        await Progress.saveUserResponse(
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
      const scoreMeta = await Progress.getAttemptScoreMeta(attemptId, client);
      const gradedResponses = await Progress.getAttemptResponses(attemptId, client);
      const computed = computeAttemptBandScores(gradedResponses, {
        examType: scoreMeta.exam_type,
        testCategory: scoreMeta.test_category,
      });
      await Progress.finalizeAttempt(
        attemptId,
        {
          // Server-graded only; client-sent scores are forgeable.
          overall_band_score: computed.overall_band_score,
          reading_score: computed.reading_score,
          listening_score: computed.listening_score,
          writing_score: computed.writing_score,
          speaking_score: computed.speaking_score,
          feedback: "Offline data synchronized. Running AI Evaluators...",
          client_completed_at: testData.client_completed_at,
          // attempt_status_enum has no "pending"; keep AI wait as in_progress + sync pending
          status: "in_progress",
          sync_status: "pending",
        },
        client,
      );
      await client.query("COMMIT");
    } else {
      attemptId = attemptRecord ? attemptRecord.id : attemptId;
      await client.query("COMMIT");
      console.log(`[RESUMING WORKER]: Processing AI pipelines for attempt scope id: ${attemptId}`);
    }
    releaseClient();
    const responses = await Progress.getAttemptResponses(attemptId);
    const testMeta = await Progress.getAttemptById(attemptId);
    const scoreMeta = await Progress.getAttemptScoreMeta(attemptId);
    const examType = scoreMeta?.exam_type || testMeta?.test_type || "IELTS";
    const isPte = String(examType).toUpperCase() === "PTE";
    const isSingular = (scoreMeta?.test_category || "") === "singular_module";
    let cumulativeFeedback = [];
    // Writing/Speaking ke tips alag jama hote hain, end mein ek ek line banti hai
    const writingTips = [];
    const speakingTips = [];
    const writingScores = [];
    const speakingScores = [];

    // This is a comment: Phase B — one Redis slot per attempt; online path may pre-set mockAiAllowed
    let mockAiAllowed = job.data.mockAiAllowed;
    if (mockAiAllowed === undefined) {
      const budget = await tryConsumeMockAiSlot(userId);
      mockAiAllowed = budget.allowed;
      if (!budget.allowed) {
        console.warn(
          `[PHASE B BUDGET]: user ${userId} mock AI skipped (${budget.reason}) used=${budget.used}/${budget.limit}`,
        );
      }
    }
    if (!mockAiAllowed) {
      cumulativeFeedback.push(MOCK_AI_SKIP_FEEDBACK);
    }

    const writingJobs = [];
    const speakingJobs = [];

    for (const resp of responses) {
      const qType = (resp.question_type || "").toLowerCase();
      const subType = (resp.sub_question_type || "").toLowerCase();
      const isWritingAi =
        qType === "writing" ||
        qType === "essay" ||
        ["chart_description", "opinion", "discussion", "problem_solution", "advantages_disadvantages", "two_part_question", "request_information", "explain_situation", "provide_opinion", "task_1", "task_2"].includes(subType);
      const isSpeakingAi =
        qType === "speaking" ||
        ["part_1", "part_2", "part_3"].includes(subType);
      if (isWritingAi) {
        writingJobs.push(resp);
      } else if (isSpeakingAi) {
        speakingJobs.push(resp);
      }
    }

    // Parallel per-task eval — fast-path answers finish instantly; real essays still call Gemini.
    await Promise.all(
      writingJobs.map(async (resp) => {
        if (!mockAiAllowed) {
          await Progress.updateResponseAiFeedback(
            attemptId,
            resp.question_id,
            MOCK_AI_SKIP_FEEDBACK,
          ).catch(() => {});
          return;
        }
        try {
          const essayText =
            resp.user_answer?.text_essay ||
            (typeof resp.user_answer === "string" ? resp.user_answer : "");
          const fb = await writingEvaluation.evaluateWriting(
            userId,
            attemptId,
            examType,
            resp.question_text,
            essayText,
            {
              skipScoreUpdate: true,
              minWords: resp.min_words || 0,
            },
          );
          const band = Number(fb.overall_band_score) || 0;
          if (band > 0) {
            writingScores.push({
              band,
              sub_question_type: resp.sub_question_type || "",
            });
          }
          const critique = formatFeedbackText(
            fb.improvement_suggestions ||
              fb.detailed_analysis ||
              fb.general_critique,
          );
          if (critique) writingTips.push(critique);
          const writingPayload = JSON.stringify({
            type: "writing",
            overall_band_score: band,
            task_response_score: Number(fb.task_response_score) || band,
            coherence_cohesion_score: Number(fb.coherence_cohesion_score) || band,
            lexical_resource_score: Number(fb.lexical_resource_score) || band,
            grammatical_range_score: Number(fb.grammatical_range_score) || band,
            improvement_tips: critique || `Writing band ${band}`,
            word_count: Number(fb.word_count) || 0,
            fast_path: !!fb._fast_path,
          });
          await Progress.updateResponseAiFeedback(
            attemptId,
            resp.question_id,
            writingPayload,
          ).catch((e) =>
            console.warn("[AI] per-question writing feedback:", e.message),
          );
        } catch (err) {
          console.error(
            `[AI RECOVERY ERROR]: Attempt ID ${attemptId} Writing Evaluation failure: `,
            err,
          );
        }
      }),
    );

    // Step 5: speaking sawal 2-2 karke (8 ek saath bhejne se rate limit lagti thi)
    await runWithLimit(speakingJobs, SPEAKING_CONCURRENCY, async (resp) => {
      // Personal Introduction (PTE): score nahi hota, AI call bhi nahi; sirf record rehti hai
      if (isUnscoredSpeakingPrompt(resp.question_text, resp.sub_question_type)) {
        await Progress.updateResponseAiFeedback(
          attemptId,
          resp.question_id,
          JSON.stringify({
            type: "speaking",
            not_scored: true,
            overall_band_score: 0,
            fluency_coherence_score: 0,
            lexical_resource_score: 0,
            grammatical_range_score: 0,
            pronunciation_feedback: "",
            improvement_tips: "This task is not scored. Your recording is saved with your attempt.",
            transcribed_text: "",
            fast_path: false,
          }),
        ).catch(() => {});
        return;
      }
      if (!mockAiAllowed) {
        await Progress.updateResponseAiFeedback(
          attemptId,
          resp.question_id,
          MOCK_AI_SKIP_FEEDBACK,
        ).catch(() => {});
        return;
      }
      try {
        const sData = { ...resolveSpeakingInput(resp), examType };
        if (!sData.transcribedText && !sData.audioUrl) {
          console.warn(
            `[AI RECOVERY]: Attempt ${attemptId} speaking q ${resp.question_id} had no audio/transcript`,
          );
          // recording hi nahi thi: score mat do, average mein bhi mat jodo
          await Progress.updateResponseAiFeedback(
            attemptId,
            resp.question_id,
            JSON.stringify({
              type: "speaking",
              overall_band_score: 0,
              fluency_coherence_score: 0,
              lexical_resource_score: 0,
              grammatical_range_score: 0,
              pronunciation_feedback: "No speech detected.",
              improvement_tips: "No recording was submitted for this question.",
              transcribed_text: "",
              fast_path: false,
            }),
          ).catch(() => {});
          return;
        }
        const fb = await speakingEvaluation.evaluateSpeakingTask(
          userId,
          attemptId,
          sData,
          { skipScoreUpdate: true },
        );
        const band = Number(fb.overall_band_score) || 0;
        if (band > 0) speakingScores.push(band);
        const critique = formatFeedbackText(
          fb.improvement_tips ||
            fb.improvement_suggestions ||
            fb.detailed_analysis,
        );
        if (critique) speakingTips.push(critique);
        const speakingPayload = JSON.stringify({
          type: "speaking",
          overall_band_score: band,
          fluency_coherence_score: Number(fb.fluency_coherence_score) || 0,
          lexical_resource_score: Number(fb.lexical_resource_score) || 0,
          grammatical_range_score: Number(fb.grammatical_range_score) || 0,
          pronunciation_feedback:
            typeof fb.pronunciation_feedback === "string"
              ? fb.pronunciation_feedback
              : fb.pronunciation_feedback
                ? String(fb.pronunciation_feedback)
                : "",
          improvement_tips: critique || `Speaking band ${band}`,
          transcribed_text:
            fb.transcribed_text || sData.transcribedText || "",
          fast_path: !!fb._fast_path,
        });
        await Progress.updateResponseAiFeedback(
          attemptId,
          resp.question_id,
          speakingPayload,
        ).catch((e) =>
          console.warn("[AI] per-question speaking feedback:", e.message),
        );
      } catch (err) {
        console.error(
          `[AI RECOVERY ERROR]: Attempt ID ${attemptId} Speaking Evaluation failure: `,
          err,
        );
      }
    });
    const avgOrZero = (scores) => {
      if (!scores.length) return 0;
      const mean = scores.reduce((a, b) => a + b, 0) / scores.length;
      return isPte ? Math.round(mean * 10) / 10 : Math.round(mean * 2) / 2;
    };
    const calculatedWritingScore =
      aggregateWritingBand(writingScores, examType) ||
      Number(testData.writing_score) ||
      0;
    const calculatedSpeakingScore = avgOrZero(speakingScores) || Number(testData.speaking_score) || 0;
    const readingEval = evaluateReadingSection(responses, examType);
    const listeningEval = evaluateListeningSection(responses, examType);
    const rScore = readingEval.total
      ? readingEval.band
      : Number(testMeta?.reading_score) || Number(testData.reading_score) || 0;
    const lScore = listeningEval.total
      ? listeningEval.band
      : Number(testMeta?.listening_score) || Number(testData.listening_score) || 0;
    const wScore = calculatedWritingScore;
    const sScore = calculatedSpeakingScore;
    const tipLine = (label, tips) => {
      const uniq = [...new Set(tips.map((t) => String(t).trim()).filter(Boolean))].slice(0, 3);
      return uniq.length ? `${label}: ${uniq.join(" ")}` : "";
    };
    const writingLine = tipLine("Writing", writingTips);
    const speakingLine = tipLine("Speaking", speakingTips);
    if (speakingLine) cumulativeFeedback.push(speakingLine);
    if (writingLine) cumulativeFeedback.push(writingLine);
    if (readingEval.total) cumulativeFeedback.unshift(readingEval.feedback);
    if (listeningEval.total) cumulativeFeedback.unshift(listeningEval.feedback);
    let computedBand;
    if (isSingular) {
      computedBand = sScore || wScore || rScore || lScore || 0;
    } else {
      computedBand = (rScore + lScore + wScore + sScore) / 4;
    }
    if (!isPte) {
      computedBand = Math.round(computedBand * 2) / 2;
    } else {
      computedBand = Math.round(computedBand * 10) / 10;
    }
    await Progress.updateAttemptScores(attemptId, {
      overall_band_score: computedBand,
      reading_score: rScore,
      listening_score: lScore,
      writing_score: wScore,
      speaking_score: sScore,
      feedback: cumulativeFeedback.join("\n\n") || "Test data compiled and synchronized successfully by Testiva AI.",
      status: "completed",
    });
    await pool.query(
      "UPDATE test_attempts SET sync_status = 'synced', status = 'completed', updated_at = NOW() WHERE id = $1::uuid", 
      [attemptId]
    );
    await Progress.updateUserStats(userId);
    await cacheDelByPrefix(`test:mobile:${userId}:`);

    const titleRow = await pool.query(
      `SELECT t.title FROM test_attempts ta JOIN tests t ON ta.test_id = t.id WHERE ta.id = $1::uuid`,
      [attemptId],
    );
    const testTitle = titleRow.rows[0]?.title || "Mock Test";
    try {
      await handleTestResultSyncedNotification(getSocketServer(), {
        userId,
        attemptId,
        testTitle,
      });
    } catch (notifyErr) {
      console.error("[SYNC NOTIFY ERROR]:", notifyErr.message);
    }

    return { success: true, attemptId };

  } catch (error) {
    try {
      if (!released) {
        await client.query("ROLLBACK");
      }
    } catch (e) {}
    console.error(`[WORKER RUNTIME CRASH]: Job failed for user ${userId}: `, error);
    throw error;
  } finally {
    releaseClient();
  }
});
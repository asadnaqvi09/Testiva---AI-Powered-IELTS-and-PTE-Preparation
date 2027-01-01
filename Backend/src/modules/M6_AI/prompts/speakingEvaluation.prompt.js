import { speakingRubric } from "../rubrics/speaking.rubric.js";

const isPteExam = (examType) => String(examType || "").toUpperCase() === "PTE";

const scoringRules = (examType) => `
Scoring rules (strict — follow exactly):
- Score ONLY how well the student answered THIS question. Off-topic or non-answers must score very low.
- Non-answer / placeholder speech ("hello", "hi", "test", "um", silence, gibberish, repeating one word): overall_band_score MUST be 1.0–2.0.
- Extremely short undeveloped answers (under ~8 words) that barely address the question: max overall 3.0.
- Partial but relevant short answers: typically 3.5–4.5.
- Clear, relevant, developed answers with adequate language: 5.0+.
- Do NOT inflate scores for politeness, accent alone, or recording a greeting.
- ${isPteExam(examType) ? "Use an internal 0-9 scale in 0.5 steps (9 = top PTE performance)" : "Use IELTS half-bands (0.5 steps)"} for overall and criteria scores between ${speakingRubric.scoring_system.min} and ${speakingRubric.scoring_system.max}.
- Negative markers to penalize: ${speakingRubric.negative_markers.join("; ")}.
- improvement_tips must mention what was wrong with THIS response (e.g. only said "hello") and how to improve for THIS question.${isPteExam(examType) ? "\n- Do NOT mention IELTS or \"band\" anywhere in the feedback text. Judge it as a PTE Academic speaking task: content, oral fluency and pronunciation." : ""}
`;

const examinerLine = (examType) =>
  isPteExam(examType)
    ? "You are a PTE Academic speaking examiner."
    : "You are an IELTS speaking examiner using official band descriptors.";

export const speakingPromptTemplate = (
  transcribedText,
  durationSeconds,
  questionText = "",
  cueCard = "",
  examType = "IELTS",
) =>
  `${examinerLine(examType)}
Question the student was asked:
"""${questionText || "(not provided)"}"""
${cueCard ? `Cue card:\n"""${cueCard}"""\n` : ""}
Student transcript (${durationSeconds}s):
"""${transcribedText}"""
Evaluate how well they answered THIS question.
${scoringRules(examType)}
Return strict JSON: {"overall_band_score": number, "fluency_coherence_score": number, "lexical_resource_score": number, "grammatical_range_score": number, "pronunciation_feedback": string, "improvement_tips": string, "transcribed_text": string, "task_relevant": boolean}`;

/** Audio-native speaking evaluation (Gemini multimodal). STT transcript is optional context. */
export const speakingAudioPromptTemplate = (
  questionText = "",
  cueCard = "",
  transcribedText = "",
  examType = "IELTS",
) =>
  `${examinerLine(examType)}
Listen to the attached student audio response.
Question the student was asked:
"""${questionText || "(not provided)"}"""
${cueCard ? `Cue card:\n"""${cueCard}"""\n` : ""}
${transcribedText ? `Optional transcript hint (may be imperfect):\n"""${transcribedText}"""\n` : ""}
Assess fluency/coherence, lexical resource, grammatical range, and pronunciation from the audio.
${scoringRules(examType)}
If the audio is only a greeting, filler, silence, or does not answer the question, keep overall_band_score between 1.0 and 2.0.
Return strict JSON: {"overall_band_score": number, "fluency_coherence_score": number, "lexical_resource_score": number, "grammatical_range_score": number, "pronunciation_feedback": string, "improvement_tips": string, "transcribed_text": string, "task_relevant": boolean}`;

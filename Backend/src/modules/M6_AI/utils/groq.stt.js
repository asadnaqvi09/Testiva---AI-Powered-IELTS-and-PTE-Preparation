import { isGroqConfigured } from "../../../config/groq.js";

// Groq Whisper endpoint aur model (env se badal sakte hain)
const GROQ_STT_URL =
  process.env.GROQ_STT_URL || "https://api.groq.com/openai/v1/audio/transcriptions";
const GROQ_STT_MODEL = process.env.GROQ_STT_MODEL || "whisper-large-v3-turbo";

// Cloudinary audio URL ko Groq Whisper se text banata hai. Audio hum download nahi karte, Groq khud URL se utha leta hai.
export const transcribeWithGroq = async (audioUrl, { timeoutMs = 30000 } = {}) => {
  if (!isGroqConfigured()) throw new Error("GROQ_API_KEY missing");
  if (!audioUrl || typeof audioUrl !== "string") throw new Error("audioUrl is required");

  const form = new FormData();
  form.append("url", audioUrl);
  form.append("model", GROQ_STT_MODEL);
  form.append("language", "en");
  form.append("response_format", "verbose_json");

  const res = await fetch(GROQ_STT_URL, {
    method: "POST",
    headers: { Authorization: `Bearer ${process.env.GROQ_API_KEY}` },
    body: form,
    signal: AbortSignal.timeout(timeoutMs),
  });

  const raw = await res.text();
  if (!res.ok) {
    // status saath bhej rahe hain taake 429 aur baqi errors alag pehchane jayein
    const err = new Error(`Groq STT HTTP ${res.status}: ${raw.slice(0, 200)}`);
    err.status = res.status;
    throw err;
  }

  const json = JSON.parse(raw);
  const segments = Array.isArray(json.segments) ? json.segments : [];
  const avg = (arr) => (arr.length ? arr.reduce((a, b) => a + b, 0) / arr.length : null);

  return {
    text: String(json.text || "").trim(),
    durationSeconds: Number(json.duration) || null,
    // -0 ke qareeb = awaaz saaf aur confident, bohat negative = unclear
    confidence: avg(segments.map((s) => Number(s.avg_logprob)).filter(Number.isFinite)),
    noSpeechProb: Math.max(0, ...segments.map((s) => Number(s.no_speech_prob) || 0)),
    segments: segments.map((s) => ({ start: s.start, end: s.end, text: s.text })),
    model_used: GROQ_STT_MODEL,
  };
};
import "./env.js";

// This is a comment: Groq OpenAI-compatible chat API (Phase A/B — recommendation tips only)
export const GROQ_API_URL =
  process.env.GROQ_API_URL || "https://api.groq.com/openai/v1/chat/completions";

// This is a comment: free-tier replacement for retired llama-3.1-8b-instant (Aug 2026)
export const GROQ_MODEL_ID = process.env.GROQ_MODEL || "openai/gpt-oss-20b";

export const isGroqConfigured = () =>
  Boolean(process.env.GROQ_API_KEY && String(process.env.GROQ_API_KEY).trim());

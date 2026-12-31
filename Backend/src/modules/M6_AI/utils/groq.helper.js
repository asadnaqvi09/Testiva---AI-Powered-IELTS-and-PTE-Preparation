import { GROQ_API_URL, GROQ_MODEL_ID, isGroqConfigured } from "../../../config/groq.js";

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// This is a comment: strip markdown fences then parse — O(n) in response length
export const parseGroqJson = (rawText) => {
  const clean = String(rawText || "")
    .replace(/```json|```/gi, "")
    .trim();
  try {
    return JSON.parse(clean);
  } catch {
    const start = clean.indexOf("{");
    const end = clean.lastIndexOf("}");
    if (start >= 0 && end > start) {
      return JSON.parse(clean.slice(start, end + 1));
    }
    throw new Error("Failed to parse Groq JSON response");
  }
};

const isRetryableGroqError = (status, message) => {
  if (status === 429 || status === 503) return true;
  return /JSON|Unterminated|rate limit|overloaded/i.test(String(message || ""));
};

/**
 * Text-only Groq call — no extra npm dependency.
 * Time: O(1) network round-trips (maxAttempts fixed, default 2 for Phase A gentleness).
 * Space: O(1) beyond prompt + response strings.
 */
export const generateJsonFromGroq = async (prompt, maxAttempts = 2, options = {}) => {
  // options: model, temperature, maxTokens, reasoningEffort, systemPrompt (defaults purane tips wale hi hain)
  const model = options.model || GROQ_MODEL_ID;
  const temperature = options.temperature ?? 0.5;
  const maxTokens = options.maxTokens ?? 300;
  const reasoningEffort = /gpt-oss/i.test(model) ? options.reasoningEffort : undefined;
  if (!isGroqConfigured()) {
    throw new Error("GROQ_API_KEY missing — use SQL tip fallback");
  }

  let lastError;
  for (let attempt = 1; attempt <= maxAttempts; attempt += 1) {
    try {
      const response = await fetch(GROQ_API_URL, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${process.env.GROQ_API_KEY}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          model,
          temperature,
          max_tokens: maxTokens,
          ...(reasoningEffort ? { reasoning_effort: reasoningEffort } : {}),
          response_format: { type: "json_object" },
          messages: [
            {
              role: "system",
              content: options.systemPrompt || "Return only valid JSON. No markdown.",
            },
            { role: "user", content: prompt },
          ],
        }),
      });

      const rawBody = await response.text();
      if (!response.ok) {
        const err = new Error(`Groq HTTP ${response.status}: ${rawBody.slice(0, 200)}`);
        if (isRetryableGroqError(response.status, rawBody) && attempt < maxAttempts) {
          // This is a comment: linear backoff — avoid burning free quota on thundering herd
          await sleep(800 * attempt);
          lastError = err;
          continue;
        }
        throw err;
      }

      const payload = JSON.parse(rawBody);
      const text = payload?.choices?.[0]?.message?.content;
      if (!text) throw new Error("Groq returned empty content");
      return parseGroqJson(text);
    } catch (err) {
      lastError = err instanceof Error ? err : new Error(String(err));
      if (isRetryableGroqError(0, lastError.message) && attempt < maxAttempts) {
        await sleep(800 * attempt);
        continue;
      }
      throw lastError;
    }
  }
  throw lastError || new Error("Groq request failed");
};

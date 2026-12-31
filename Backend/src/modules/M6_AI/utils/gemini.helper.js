import { model } from "../../../config/gemini.js";
import { getGeminiMaxAttempts } from "../../../config/showcase.js";

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// clean and optimized code — map SDK errors to missing-key messaging
const normalizeGeminiError = (err) => {
  const message = String(err?.message || err || "");
  if (
    !process.env.GEMINI_API_KEY ||
    /API[_ ]?KEY|api key|PERMISSION_DENIED|UNAUTHENTICATED|401|403/i.test(message)
  ) {
    return new Error("Gemini key missing or invalid in Backend .env (GEMINI_API_KEY)");
  }
  return err instanceof Error ? err : new Error(message);
};

const isRetryableGeminiError = (err) => {
  const message = String(err?.message || err || "");
  return (
    message.includes("503") ||
    message.includes("429") ||
    message.includes("high demand") ||
    message.includes("JSON") ||
    message.includes("Unterminated string")
  );
};

// 429 par Gemini ka bataya hua retryDelay parse karo (cap 65s)
const parseRetryDelayMs = (err) => {
  const msg = String(err?.message || "");
  const m = msg.match(/retry in ([\d.]+)s/i) || msg.match(/"retryDelay":"(\d+)s"/);
  const sec = m ? Number(m[1]) : 30;
  return Math.min(Math.ceil(sec) * 1000 + 1000, 65000);
};

// per-minute 429 par kitni baar wait karke dobara try karna hai
const MAX_429_WAITS = 2;

export const parseGeminiJson = (rawText) => {
  const clean = rawText.replace(/```json|```/gi, "").trim();
  try {
    return JSON.parse(clean);
  } catch {
    const start = clean.indexOf("{");
    const end = clean.lastIndexOf("}");
    if (start >= 0 && end > start) {
      return JSON.parse(clean.slice(start, end + 1));
    }
    throw new Error("Failed to parse Gemini JSON response");
  }
};

const runGeminiWithRetry = async (content, maxAttempts) => {
  const attempts = maxAttempts ?? getGeminiMaxAttempts();
  if (!process.env.GEMINI_API_KEY) {
    throw new Error("Gemini key missing or invalid in Backend .env (GEMINI_API_KEY)");
  }
  let lastError;
  let waits429 = 0;
  for (let attempt = 1; attempt <= attempts; attempt += 1) {
    try {
      const result = await model.generateContent(content);
      const text = (await result.response).text().trim();
      return parseGeminiJson(text);
    } catch (err) {
      lastError = normalizeGeminiError(err);
      const msg = String(err?.message || "");

      // per-minute 429: retryDelay tak ruko (daily quota par wait bekar hai)
      if (msg.includes("429") && !/PerDay/i.test(msg) && waits429 < MAX_429_WAITS) {
        waits429 += 1;
        const waitMs = parseRetryDelayMs(err);
        console.warn(`[Gemini] 429, waiting ${waitMs}ms (wait ${waits429}/${MAX_429_WAITS})`);
        await sleep(waitMs);
        attempt -= 1; // 429 wait ko attempt count mat karo
        continue;
      }

      // daily quota 429: retry mat karo
      if (msg.includes("429") && /PerDay/i.test(msg)) throw lastError;

      if (isRetryableGeminiError(err) && attempt < attempts) {
        await sleep(1000 * attempt);
        continue;
      }
      throw lastError;
    }
  }
  throw normalizeGeminiError(lastError);
};

export const generateJsonFromPrompt = async (prompt, maxAttempts) =>
  runGeminiWithRetry(prompt, maxAttempts);

/**
 * Multimodal Gemini call (text + inline audio/image parts).
 * @param {Array<string|{text?:string,inlineData?:{mimeType:string,data:string}}>} parts
 */
export const generateJsonFromMultimodal = async (parts, maxAttempts) =>
  runGeminiWithRetry(parts, maxAttempts);
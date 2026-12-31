import { GoogleGenerativeAI } from "@google/generative-ai";
import "./env.js";

export const GEMINI_MODEL_ID = process.env.GEMINI_MODEL || "gemini-3.6-flash";

const genAI = new GoogleGenerativeAI(process.env.GEMINI_API_KEY);

export const model = genAI.getGenerativeModel({
  model: GEMINI_MODEL_ID,
  generationConfig: {
    responseMimeType: "application/json",
    // scoring ke liye kam temperature (consistent bands); env se badal sakte ho
    temperature: Number(process.env.GEMINI_TEMPERATURE) || 0.3,
    maxOutputTokens: 2000,
  },
});

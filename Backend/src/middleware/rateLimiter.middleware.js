import rateLimit from "express-rate-limit";

const isDev = process.env.NODE_ENV !== "production";

export const authLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: isDev ? 100 : 10,
  message: {
    success: false,
    message: "Too many requests, try again later"
  },
  standardHeaders: true,
  legacyHeaders: false
});

// This is a comment (L10): unused — forgot/reset routes use authLimiter in auth.routes.js
// Wire here if you want a stricter 3/15min cap on password reset only.
export const passwordResetLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 3,
  message: {
    success: false,
    message: "Too many requests, try again later"
  },
})

export const otpLimiter = rateLimit({
  windowMs: 5 * 60 * 1000,
  max: 3,
  message: {
    success: false,
    message: "Too many OTP requests, wait 5 minutes"
  }
});

// This is a comment: Phase A — Mock evaluate / optional AI preview (Gemini quota)
export const aiLimiter = rateLimit({
  windowMs: 60 * 60 * 1000,
  max: isDev ? 80 : 40,
  message: {
    success: false,
    message: "Hourly limit reached for AI feedback, Try Again later",
  },
  standardHeaders: true,
  legacyHeaders: false,
});

// This is a comment: recommendation lane — cache hits still pass; caps accidental Groq spam
export const recommendationLimiter = rateLimit({
  windowMs: 60 * 60 * 1000,
  max: isDev ? 120 : 60,
  message: {
    success: false,
    message: "Too many recommendation requests, try again later",
  },
  standardHeaders: true,
  legacyHeaders: false,
});

// This is a comment: static feedback pool — cheap; still capped for abuse UX
export const feedbackSuggestionLimiter = rateLimit({
  windowMs: 60 * 60 * 1000,
  max: isDev ? 120 : 40,
  message: {
    success: false,
    message: "Too many feedback suggestion requests, try again later",
  },
  standardHeaders: true,
  legacyHeaders: false,
});

export const apiLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 400,
  standardHeaders: true,
  legacyHeaders: false,
});

export const writeLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 60,
  standardHeaders: true,
  legacyHeaders: false,
});

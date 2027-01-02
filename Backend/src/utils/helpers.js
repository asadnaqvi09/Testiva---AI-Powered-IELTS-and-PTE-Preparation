import { paidExams, viewableExams } from "../modules/M8_Payment/services/entitlement.js";
import bcrypt from "bcrypt";

export const hashPassword = async (password) => {
  return await bcrypt.hash(password, 10);
};

export const hashOTP = async (otp) => {
  return await bcrypt.hash(String(otp), 10);
};

export const compareOTP = async (otp, hashedOTP) => {
  return await bcrypt.compare(String(otp), hashedOTP);
};

export const generateOTP = () => {
  return Math.floor(1000 + Math.random() * 9000).toString();
};

export const resolveSubscription = (user) => {
  return user.role === "admin" ? "premium" : user.subscription;
};

/**
 * Content unlock track from payment / admin.
 * BOTH = premium (or paid BOTH). Else paid IELTS/PTE. Else fall back to preference.
 */
export const resolveUnlockedExam = (user) => {
  // Plan A: sirf PAID exams. Preference yahan wapas nahi aati (wo sirf free tests deti hai).
  const paid = paidExams(user);
  if (paid.length === 2) return "BOTH";
  return paid[0] || null;
};

// Jin exams ke tests user ko dikhte hain: paid + onboarding preference (free tests)
export const getAllowedExamTypes = (user) => viewableExams(user);

export const canAccessExamType = (user, examType) => {
  const type = (examType || "").toString().trim().toUpperCase();
  return getAllowedExamTypes(user).includes(type);
};

export const sendError = (res, err) => res.status(err.statusCode || 500).json({
  success: false,
  message: err.message || 'Internal server error',
  errors: err.errors || [],
});

export const buildPagination = ({ page, limit, total }) => {
  const totalPages = Math.ceil(total / limit) || 1;
  return {
    page,
    limit,
    total,
    pages: totalPages,
    totalPages,
  };
};
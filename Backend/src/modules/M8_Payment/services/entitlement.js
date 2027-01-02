// Pure entitlement rules. Repurchase never downgrades access.
// PLAN A: onboarding preference sirf FREE tests deti hai. Premium-flagged tests ke liye exam PAID hona chahiye.
const RANK = { free: 0, basic: 1, premium: 2 };

const unionExam = (a, b) => {
  if (!a) return b || null;
  if (!b) return a;
  if (a === "BOTH" || b === "BOTH") return "BOTH";
  return a === b ? a : "BOTH";
};

/** current: { subscription, unlocked_exam }, plan: catalog entry -> new { subscription, unlocked_exam } */
export const mergeEntitlement = (current, plan) => {
  const curSub = current?.subscription || "free";
  const subscription = (RANK[plan.subscription] ?? 0) >= (RANK[curSub] ?? 0) ? plan.subscription : curSub;
  let unlocked_exam = unionExam(current?.unlocked_exam || null, plan.unlocked_exam);
  if (subscription === "premium") unlocked_exam = "BOTH";
  return { subscription, unlocked_exam };
};

/**
 * After a FULL refund: rebuild access from the remaining paid payments
 * (each row: { subscription, unlocked_exam }). Half-refunded payments still count.
 * No remaining payments -> free / NULL.
 */
export const recalcEntitlement = (payments) => {
  let subscription = "free";
  let unlocked_exam = null;
  for (const p of payments) {
    if ((RANK[p.subscription] ?? 0) > (RANK[subscription] ?? 0)) subscription = p.subscription;
    unlocked_exam = unionExam(unlocked_exam, p.unlocked_exam || null);
  }
  if (subscription === "premium") unlocked_exam = "BOTH";
  if (subscription === "free") unlocked_exam = null;
  return { subscription, unlocked_exam };
};

const EXAMS = ["IELTS", "PTE"];
const norm = (v) => String(v || "").trim().toUpperCase();

/** Jin exams ke premium tests user ne PAID kiye hain (admin / premium = dono). Preference yahan shamil nahi. */
export const paidExams = (user) => {
  if (!user) return [];
  if (user.role === "admin" || user.subscription === "premium") return [...EXAMS];
  const v = norm(user.unlocked_exam);
  if (v === "BOTH") return [...EXAMS];
  return EXAMS.includes(v) ? [v] : [];
};

/** Purana naam (payment.service / controller use karte hain): ab matlab = sirf paid exams. */
export const ownedExams = paidExams;

/** Jin exams ke tests user ko list mein dikhte hain: paid + onboarding preference (free tests ke liye). */
export const viewableExams = (user) => {
  if (!user) return [];
  const set = new Set(paidExams(user));
  const pref = norm(user.preference);
  if (EXAMS.includes(pref)) set.add(pref);
  return EXAMS.filter((e) => set.has(e));
};

/** Premium-flagged test kholne ke liye us exam ka paid hona zaroori hai. */
export const canOpenPremiumTest = (user, examType) => paidExams(user).includes(norm(examType));

/** true sirf tab jab plan se koi naya PAID exam milta ho (warna khareedna bekar hai). */
export const planAddsAccess = (user, plan) => {
  const owned = paidExams(user);
  const needed = plan.unlocked_exam === "BOTH" ? EXAMS : [plan.unlocked_exam];
  return needed.some((e) => !owned.includes(e));
};

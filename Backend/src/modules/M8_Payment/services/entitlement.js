// Pure entitlement rules. Repurchase never downgrades access.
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

/** Exams jo user pehle se khol sakta hai: admin/premium = dono; paid track + registration preference milkar. */
export const ownedExams = (user) => {
  if (!user) return [];
  if (user.role === "admin" || user.subscription === "premium") return [...EXAMS];
  const owned = new Set();
  for (const v of [norm(user.unlocked_exam), norm(user.preference)]) {
    if (v === "BOTH") EXAMS.forEach((e) => owned.add(e));
    else if (EXAMS.includes(v)) owned.add(v);
  }
  return EXAMS.filter((e) => owned.has(e));
};

/** true sirf tab jab plan se koi naya exam milta ho (warna khareedna bekar hai). */
export const planAddsAccess = (user, plan) => {
  const owned = ownedExams(user);
  const needed = plan.unlocked_exam === "BOTH" ? EXAMS : [plan.unlocked_exam];
  return needed.some((e) => !owned.includes(e));
};

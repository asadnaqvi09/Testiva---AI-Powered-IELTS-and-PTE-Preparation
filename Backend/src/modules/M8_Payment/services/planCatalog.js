// Single source of truth for plans. Prices are integer paisa, computed on the server only.
import { paidExams } from "./entitlement.js";

const toPaisa = (rupees, fallbackRupees) => {
  const n = Number(rupees);
  const value = Number.isFinite(n) && n > 0 ? n : fallbackRupees;
  return Math.round(value * 100);
};

export const getPlanCatalog = (env = process.env) => {
  const basic = toPaisa(env.PAYMENT_BASIC_PRICE_PKR, 100);
  const premium = toPaisa(env.PAYMENT_PREMIUM_PRICE_PKR, 150);
  return {
    basic_ielts: { key: "basic_ielts", label: "Basic IELTS", subscription: "basic", unlocked_exam: "IELTS", amount: basic, currency: "PKR" },
    basic_pte: { key: "basic_pte", label: "Basic PTE", subscription: "basic", unlocked_exam: "PTE", amount: basic, currency: "PKR" },
    premium: { key: "premium", label: "Premium (IELTS + PTE)", subscription: "premium", unlocked_exam: "BOTH", amount: premium, currency: "PKR" },
  };
};

export const getPlan = (planKey, env = process.env) => getPlanCatalog(env)[planKey] || null;

/**
 * Is user ke liye plan ki asal qeemat (paisa).
 * Basic (ek exam) le chuke user ke liye Premium = Premium - Basic (sirf farq). Baqi sab full price.
 * Server hi qeemat tay karta hai; client sirf plan key bhejta hai.
 */
export const priceForUser = (user, plan, env = process.env) => {
  const full = plan.amount;
  if (plan.key === "premium" && user && user.subscription === "basic" && paidExams(user).length === 1) {
    const basic = getPlanCatalog(env).basic_ielts.amount;
    const upgrade = Math.max(full - basic, 0);
    if (upgrade > 0) return { amount: upgrade, full_amount: full, is_upgrade: true };
  }
  return { amount: full, full_amount: full, is_upgrade: false };
};

export const formatPkr = (paisa) => {
  const rupees = paisa / 100;
  return `Rs ${Number.isInteger(rupees) ? rupees : rupees.toFixed(2)}`;
};

// Single source of truth for plans. Prices are integer paisa, computed on the server only.
const toPaisa = (rupees, fallbackRupees) => {
  const n = Number(rupees);
  const value = Number.isFinite(n) && n > 0 ? n : fallbackRupees;
  return Math.round(value * 100);
};

export const getPlanCatalog = (env = process.env) => {
  const basic = toPaisa(env.PAYMENT_BASIC_PRICE_PKR, 399);
  const premium = toPaisa(env.PAYMENT_PREMIUM_PRICE_PKR, 699);
  return {
    basic_ielts: { key: "basic_ielts", label: "Basic IELTS", subscription: "basic", unlocked_exam: "IELTS", amount: basic, currency: "PKR" },
    basic_pte: { key: "basic_pte", label: "Basic PTE", subscription: "basic", unlocked_exam: "PTE", amount: basic, currency: "PKR" },
    premium: { key: "premium", label: "Premium (IELTS + PTE)", subscription: "premium", unlocked_exam: "BOTH", amount: premium, currency: "PKR" },
  };
};

export const getPlan = (planKey, env = process.env) => getPlanCatalog(env)[planKey] || null;

export const formatPkr = (paisa) => {
  const rupees = paisa / 100;
  return `Rs ${Number.isInteger(rupees) ? rupees : rupees.toFixed(2)}`;
};
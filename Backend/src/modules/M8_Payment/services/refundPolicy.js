// Pure refund rules. Age is measured from the payment's created_at (UTC).
const MS_DAY = 24 * 60 * 60 * 1000;

export const getRefundWindows = (env = process.env) => ({
  fullDays: Number(env.REFUND_FULL_DAYS) > 0 ? Number(env.REFUND_FULL_DAYS) : 15,
  cardWindowDays: Number(env.REFUND_CARD_WINDOW_DAYS) > 0 ? Number(env.REFUND_CARD_WINDOW_DAYS) : 90,
});

export const daysSince = (createdAt, now = new Date()) =>
  Math.floor((now.getTime() - new Date(createdAt).getTime()) / MS_DAY);

/**
 * payment: { amount_total (paisa), refunded_amount, status, created_at }
 * returns { eligible, type: 'full'|'half'|null, amount, days, reason }
 */
export const computeRefund = (payment, now = new Date(), env = process.env) => {
  const { fullDays, cardWindowDays } = getRefundWindows(env);
  const days = daysSince(payment.created_at, now);
  const total = Number(payment.amount_total) || 0;
  if (payment.status !== "completed" || (payment.refunded_amount || 0) > 0) {
    return { eligible: false, type: null, amount: 0, days, reason: "already_refunded_or_not_completed" };
  }
  if (days < 0) return { eligible: false, type: null, amount: 0, days, reason: "invalid_date" };
  if (days <= fullDays) return { eligible: true, type: "full", amount: total, days, reason: null };
  if (days <= cardWindowDays) return { eligible: true, type: "half", amount: Math.floor(total / 2), days, reason: null };
  return { eligible: false, type: null, amount: 0, days, reason: "outside_refund_window" };
};
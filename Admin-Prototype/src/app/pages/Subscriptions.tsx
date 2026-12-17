import React, { useState, useEffect } from 'react';
import { CreditCard, TrendingUp, Users, Unlock, Receipt, Undo2 } from 'lucide-react';
import {
  getDashboardStats,
  getPaymentPlansAPI,
  getPaymentEventsAPI,
  getRefundPreviewAPI,
  refundPaymentAPI,
  type RefundPreview,
} from '../services/api';
import { toast } from 'sonner';
import { EmptyState, PageLoader, PageHeader, StatCard } from '../components/shared';
import { Button } from '../components/ui/button';
import { Textarea } from '../components/ui/textarea';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '../components/ui/dialog';

const PLAN_COLORS: Record<string, string> = {
  basic: '#007BFF',
  basic_ielts: '#007BFF',
  basic_pte: '#8B5CF6',
  premium: '#28A745',
};

type PlanCard = {
  plan: string;
  label: string;
  price_label: string;
  unlocked_exam: string;
  subscription: string;
  desc?: string;
};

type PaymentEventRow = {
  id: string;
  user_id: string | null;
  full_name?: string;
  email?: string;
  plan: string;
  amount_total: number | null;
  currency: string | null;
  status: string;
  provider?: string | null;
  reference_id?: string | null;
  stripe_session_id?: string | null;
  refunded_amount?: number | null;
  refund_type?: string | null;
  created_at: string;
};

const STATUS_LABEL: Record<string, { text: string; color: string }> = {
  completed: { text: 'Paid', color: '#28A745' },
  refunding: { text: 'Refunding…', color: '#F59E0B' },
  refunded: { text: 'Refunded', color: '#DC3545' },
  partially_refunded: { text: 'Half refunded', color: '#F59E0B' },
};

function formatAmount(amount: number | null, currency: string | null) {
  if (amount == null) return '—';
  const major = amount / 100;
  return `${currency || 'PKR'} ${major.toLocaleString(undefined, { maximumFractionDigits: 2 })}`;
}

export function Subscriptions() {
  const [loading, setLoading] = useState(true);
  const [plans, setPlans] = useState<PlanCard[]>([]);
  const [payOk, setPayOk] = useState(false);
  const [refundTarget, setRefundTarget] = useState<RefundPreview | null>(null);
  const [refundLoadingId, setRefundLoadingId] = useState<string | null>(null);
  const [refundReason, setRefundReason] = useState('');
  const [refundVerified, setRefundVerified] = useState(false);
  const [refundBusy, setRefundBusy] = useState(false);
  const [events, setEvents] = useState<PaymentEventRow[]>([]);
  const [eventsMeta, setEventsMeta] = useState({ page: 1, total: 0, total_pages: 1 });
  const [dbMetrics, setDbMetrics] = useState({
    totalUsers: 0,
    freeUsers: 0,
    basicUsers: 0,
    premiumUsers: 0,
    unlockedIelts: 0,
    unlockedPte: 0,
    unlockedBoth: 0,
  });

  async function loadEvents(page = 1) {
    try {
      const eventsRes = await getPaymentEventsAPI({ page, limit: 15 });
      if (eventsRes?.success && eventsRes.data) {
        setEvents(eventsRes.data.items || []);
        setEventsMeta({
          page: eventsRes.data.meta?.page || page,
          total: eventsRes.data.meta?.total || 0,
          total_pages: eventsRes.data.meta?.total_pages || 1,
        });
      }
    } catch {
      toast.error('Could not load payment events.');
    }
  }

  async function openRefund(id: string) {
    try {
      setRefundLoadingId(id);
      const res = await getRefundPreviewAPI(id);
      setRefundReason('');
      setRefundVerified(false);
      setRefundTarget(res.data);
    } catch (e: any) {
      toast.error(e?.message || 'Could not load refund details.');
    } finally {
      setRefundLoadingId(null);
    }
  }

  async function confirmRefund() {
    if (!refundTarget) return;
    try {
      setRefundBusy(true);
      const res = await refundPaymentAPI(refundTarget.payment_id, refundReason.trim());
      const kind = res.data.refund_type === 'full' ? 'Full' : 'Half';
      toast.success(`${kind} refund completed (${(res.data.refunded_amount / 100).toLocaleString(undefined, { maximumFractionDigits: 2 })} PKR).`);
      setRefundTarget(null);
      await loadEvents(eventsMeta.page);
      const statsRes = await getDashboardStats().catch(() => null);
      if (statsRes?.success && statsRes.data) {
        setDbMetrics({
          totalUsers: parseInt(statsRes.data.total_users || '0', 10),
          freeUsers: parseInt(statsRes.data.free_users || '0', 10),
          basicUsers: parseInt(statsRes.data.basic_users || '0', 10),
          premiumUsers: parseInt(statsRes.data.premium_users || '0', 10),
          unlockedIelts: parseInt(statsRes.data.unlocked_ielts || '0', 10),
          unlockedPte: parseInt(statsRes.data.unlocked_pte || '0', 10),
          unlockedBoth: parseInt(statsRes.data.unlocked_both || '0', 10),
        });
      }
    } catch (e: any) {
      toast.error(e?.message || 'Refund failed.');
    } finally {
      setRefundBusy(false);
    }
  }

  useEffect(() => {
    async function load() {
      try {
        setLoading(true);
        const [statsRes, plansRes] = await Promise.all([
          getDashboardStats().catch(() => null),
          getPaymentPlansAPI().catch(() => null),
        ]);

        if (statsRes?.success && statsRes.data) {
          setDbMetrics({
            totalUsers: parseInt(statsRes.data.total_users || '0', 10),
            freeUsers: parseInt(statsRes.data.free_users || '0', 10),
            basicUsers: parseInt(statsRes.data.basic_users || '0', 10),
            premiumUsers: parseInt(statsRes.data.premium_users || '0', 10),
            unlockedIelts: parseInt(statsRes.data.unlocked_ielts || '0', 10),
            unlockedPte: parseInt(statsRes.data.unlocked_pte || '0', 10),
            unlockedBoth: parseInt(statsRes.data.unlocked_both || '0', 10),
          });
        } else {
          toast.error('Could not load subscription stats.');
        }

        if (plansRes?.success && Array.isArray(plansRes.data)) {
          setPlans(plansRes.data);
          setPayOk(!!plansRes.safepay_configured);
        } else {
          toast.error('Could not load payment plans.');
        }

        await loadEvents(1);
      } catch {
        toast.error('Could not load subscription data.');
      } finally {
        setLoading(false);
      }
    }
    load();
  }, []);

  const totalActiveSubs = dbMetrics.basicUsers + dbMetrics.premiumUsers;

  if (loading) {
    return <PageLoader message="Loading subscription breakdown…" className="h-[70vh]" />;
  }

  return (
    <div className="space-y-5 max-w-7xl mx-auto">
      <PageHeader
        title="Subscriptions"
        subtitle="Live tier counts, plans, and Safepay payment ledger with refunds"
      />

      <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4">
        <StatCard icon={<Users size={20} />} label="Free Users" value={dbMetrics.freeUsers} sub="No paid plan" color="#6C757D" />
        <StatCard icon={<CreditCard size={20} />} label="Basic Subscribers" value={dbMetrics.basicUsers} sub="Single-exam plans" color="#F59E0B" />
        <StatCard icon={<TrendingUp size={20} />} label="Premium Subscribers" value={dbMetrics.premiumUsers} sub="Full access" color="#007BFF" />
        <StatCard icon={<Unlock size={20} />} label="Total Paid" value={totalActiveSubs} sub={`${dbMetrics.totalUsers} registered total`} color="#8B5CF6" />
      </div>

      <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
        <div className="bg-white rounded-xl border p-5 shadow-sm" style={{ borderColor: '#E5E7EB' }}>
          <p className="text-xs font-semibold uppercase text-gray-400">Unlocked IELTS</p>
          <p className="text-2xl font-bold mt-1" style={{ color: '#1A1A1A' }}>{dbMetrics.unlockedIelts}</p>
        </div>
        <div className="bg-white rounded-xl border p-5 shadow-sm" style={{ borderColor: '#E5E7EB' }}>
          <p className="text-xs font-semibold uppercase text-gray-400">Unlocked PTE</p>
          <p className="text-2xl font-bold mt-1" style={{ color: '#1A1A1A' }}>{dbMetrics.unlockedPte}</p>
        </div>
        <div className="bg-white rounded-xl border p-5 shadow-sm" style={{ borderColor: '#E5E7EB' }}>
          <p className="text-xs font-semibold uppercase text-gray-400">Unlocked Both</p>
          <p className="text-2xl font-bold mt-1" style={{ color: '#1A1A1A' }}>{dbMetrics.unlockedBoth}</p>
        </div>
      </div>

      <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
        {plans.map(plan => {
          const color = PLAN_COLORS[plan.plan] || PLAN_COLORS[plan.subscription] || '#007BFF';
          return (
            <div key={plan.plan} className="bg-white rounded-xl border p-5 shadow-sm" style={{ borderColor: '#E5E7EB' }}>
              <div className="flex items-center justify-between mb-2">
                <h3 className="font-semibold" style={{ color: '#1A1A1A' }}>{plan.label}</h3>
                <span className="text-sm font-bold" style={{ color }}>{plan.price_label} <span className="text-xs font-normal text-gray-400">one-time</span></span>
              </div>
              <p className="text-sm text-gray-600">{plan.desc || `${plan.subscription} plan`}</p>
              <p className="text-xs text-gray-400 mt-2">Unlocks: {plan.unlocked_exam}</p>
            </div>
          );
        })}
      </div>

      <div className="bg-white rounded-xl border p-5 shadow-sm" style={{ borderColor: '#E5E7EB' }}>
        <div className="flex items-center justify-between mb-3 gap-3 flex-wrap">
          <div>
            <h2 className="font-semibold" style={{ color: '#1A1A1A' }}>Payment event log</h2>
            <p className="text-xs text-gray-500 mt-0.5">{eventsMeta.total} payments · Safepay ledger (full refund within 15 days, half after)</p>
          </div>
          <div className="flex items-center gap-2">
            <Button
              type="button"
              variant="outline"
              size="sm"
              disabled={eventsMeta.page <= 1}
              onClick={() => loadEvents(eventsMeta.page - 1)}
            >
              Prev
            </Button>
            <span className="text-xs text-gray-500">
              Page {eventsMeta.page} / {eventsMeta.total_pages}
            </span>
            <Button
              type="button"
              variant="outline"
              size="sm"
              disabled={eventsMeta.page >= eventsMeta.total_pages}
              onClick={() => loadEvents(eventsMeta.page + 1)}
            >
              Next
            </Button>
          </div>
        </div>
        <div className="overflow-x-auto">
          <table className="w-full text-sm text-left">
            <thead>
              <tr className="text-xs uppercase text-gray-400 border-b" style={{ borderColor: '#E5E7EB' }}>
                <th className="py-2 pr-3 font-semibold">User</th>
                <th className="py-2 pr-3 font-semibold">Reference ID</th>
                <th className="py-2 pr-3 font-semibold">Plan</th>
                <th className="py-2 pr-3 font-semibold">Amount</th>
                <th className="py-2 pr-3 font-semibold">Status</th>
                <th className="py-2 pr-3 font-semibold">Date</th>
                <th className="py-2 font-semibold">Action</th>
              </tr>
            </thead>
            <tbody>
              {events.length === 0 ? (
                <tr>
                  <td colSpan={7}>
                    <EmptyState
                      compact
                      icon={<Receipt size={24} />}
                      title="No payment events yet"
                      description="Safepay payments will appear here once students subscribe."
                    />
                  </td>
                </tr>
              ) : (
                events.map((ev) => (
                  <tr key={ev.id} className="border-b last:border-0" style={{ borderColor: '#F3F4F6' }}>
                    <td className="py-2.5 pr-3">
                      <div className="font-medium text-gray-800 truncate max-w-[160px]">
                        {ev.full_name || '—'}
                      </div>
                      <div className="text-xs text-gray-400 truncate max-w-[160px]">{ev.email || ''}</div>
                    </td>
                    <td className="py-2.5 pr-3 font-mono text-xs text-gray-600">
                      {ev.reference_id || (ev.stripe_session_id ? `legacy ${ev.stripe_session_id.slice(0, 10)}…` : '—')}
                    </td>
                    <td className="py-2.5 pr-3">{ev.plan}</td>
                    <td className="py-2.5 pr-3">
                      {formatAmount(ev.amount_total, ev.currency)}
                      {ev.refunded_amount ? (
                        <div className="text-xs text-gray-400">
                          refunded {formatAmount(ev.refunded_amount, ev.currency)}
                        </div>
                      ) : null}
                    </td>
                    <td className="py-2.5 pr-3">
                      <span
                        className="text-xs font-semibold"
                        style={{ color: (STATUS_LABEL[ev.status] || { color: '#6C757D' }).color }}
                      >
                        {(STATUS_LABEL[ev.status] || { text: ev.status }).text}
                      </span>
                    </td>
                    <td className="py-2.5 pr-3 text-xs text-gray-500 whitespace-nowrap">
                      {ev.created_at ? new Date(ev.created_at).toLocaleString() : '—'}
                    </td>
                    <td className="py-2.5">
                      {ev.status === 'completed' && ev.provider === 'safepay' ? (
                        <Button
                          type="button"
                          variant="outline"
                          size="sm"
                          disabled={refundLoadingId === ev.id}
                          onClick={() => openRefund(ev.id)}
                        >
                          <Undo2 size={14} className="mr-1" />
                          Refund
                        </Button>
                      ) : (
                        <span className="text-xs text-gray-300">—</span>
                      )}
                    </td>
                  </tr>
                ))
              )}
            </tbody>
          </table>
        </div>
      </div>

      <div className="bg-white rounded-xl border p-5 shadow-sm" style={{ borderColor: '#E5E7EB' }}>
        <p className="text-sm text-gray-600">
          Safepay payments are {payOk ? 'configured' : 'not configured'} on the backend.
          Change a user’s plan and unlocked exam from the Users page.
        </p>
      </div>

      <Dialog open={!!refundTarget} onOpenChange={(open) => { if (!open && !refundBusy) setRefundTarget(null); }}>
        <DialogContent className="max-w-lg">
          <DialogHeader>
            <DialogTitle>Refund payment</DialogTitle>
            <DialogDescription>
              Check the student’s email request against the details below before refunding.
            </DialogDescription>
          </DialogHeader>
          {refundTarget && (
            <div className="space-y-3 text-sm">
              <div className="grid grid-cols-[130px_1fr] gap-y-1.5 gap-x-3">
                <span className="text-gray-500">Student</span>
                <span className="font-medium">{refundTarget.user.full_name || '—'}</span>
                <span className="text-gray-500">Email</span>
                <span>{refundTarget.user.email || '—'}</span>
                <span className="text-gray-500">Reference ID</span>
                <span className="font-mono">{refundTarget.reference_id || '—'}</span>
                <span className="text-gray-500">Plan</span>
                <span>{refundTarget.plan}</span>
                <span className="text-gray-500">Paid</span>
                <span>{refundTarget.amount_label} on {new Date(refundTarget.paid_at).toLocaleString()}</span>
                <span className="text-gray-500">Days elapsed</span>
                <span>{refundTarget.days_elapsed}</span>
              </div>

              {refundTarget.eligible ? (
                <div className="rounded-lg border p-3" style={{ borderColor: '#E5E7EB', background: '#F9FAFB' }}>
                  <p className="font-semibold">
                    {refundTarget.refund_type === 'full' ? 'Full refund' : 'Half refund'}: {refundTarget.refund_amount_label}
                  </p>
                  <p className="text-xs text-gray-500 mt-1">{refundTarget.access_effect}</p>
                </div>
              ) : (
                <div className="rounded-lg border p-3 text-red-600" style={{ borderColor: '#FCA5A5', background: '#FEF2F2' }}>
                  {refundTarget.blocked_reason || 'This payment cannot be refunded automatically.'}
                </div>
              )}

              {refundTarget.eligible && (
                <>
                  <Textarea
                    placeholder="Reason / note (optional)"
                    value={refundReason}
                    maxLength={500}
                    onChange={(e) => setRefundReason(e.target.value)}
                  />
                  <label className="flex items-start gap-2 text-sm cursor-pointer">
                    <input
                      type="checkbox"
                      className="mt-1"
                      checked={refundVerified}
                      onChange={(e) => setRefundVerified(e.target.checked)}
                    />
                    <span>I checked the student’s email, name and Reference ID match this payment.</span>
                  </label>
                </>
              )}
            </div>
          )}
          <DialogFooter>
            <Button type="button" variant="outline" disabled={refundBusy} onClick={() => setRefundTarget(null)}>
              Cancel
            </Button>
            <Button
              type="button"
              disabled={!refundTarget?.eligible || !refundVerified || refundBusy}
              onClick={confirmRefund}
            >
              {refundBusy ? 'Refunding…' : 'Confirm refund'}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
}

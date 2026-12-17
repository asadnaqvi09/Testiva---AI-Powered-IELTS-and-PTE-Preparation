-- 008: Safepay payments + refunds (additive only; legacy Stripe columns/rows are kept)

-- 1. Provider-neutral columns on the existing ledger
ALTER TABLE public.payment_events
  ADD COLUMN IF NOT EXISTS provider TEXT,
  ADD COLUMN IF NOT EXISTS provider_tracker TEXT,
  ADD COLUMN IF NOT EXISTS reference_id TEXT,
  ADD COLUMN IF NOT EXISTS refunded_amount INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS refund_type TEXT,          -- 'full' | 'half'
  ADD COLUMN IF NOT EXISTS refunded_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS refund_reason TEXT,
  ADD COLUMN IF NOT EXISTS refunded_by UUID REFERENCES public.users(id) ON DELETE SET NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_payment_events_provider_tracker
  ON public.payment_events(provider_tracker) WHERE provider_tracker IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_payment_events_reference_id
  ON public.payment_events(reference_id) WHERE reference_id IS NOT NULL;

-- 2. Checkout attempts: created before redirect, fulfilled once by webhook/confirm
CREATE TABLE IF NOT EXISTS public.payment_checkouts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  plan TEXT NOT NULL,
  amount INTEGER NOT NULL,                 -- paisa, server-computed
  currency TEXT NOT NULL DEFAULT 'PKR',
  provider TEXT NOT NULL DEFAULT 'safepay',
  provider_tracker TEXT UNIQUE,
  status TEXT NOT NULL DEFAULT 'pending',  -- pending | completed | failed
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_payment_checkouts_user ON public.payment_checkouts(user_id);

-- 3. Webhook de-duplication
CREATE TABLE IF NOT EXISTS public.payment_webhook_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  provider TEXT NOT NULL DEFAULT 'safepay',
  event_token TEXT NOT NULL,
  event_type TEXT,
  received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (provider, event_token)
);
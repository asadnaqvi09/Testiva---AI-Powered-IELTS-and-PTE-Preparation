-- 011: test-result notifications ka attempt_id alag column mein (pehle post_id mein ja raha tha,
-- jis ka FK posts table se hai, is liye insert fail hota tha: notifications_post_id_fkey).
-- Additive aur dobara chalane ke liye safe. Pehle ye chalao, phir backend deploy karo.

-- enum mein 'test_result_synced' maujood ho (already ho to kuch nahi hota)
DO $$ BEGIN
  ALTER TYPE public.notification_type ADD VALUE IF NOT EXISTS 'test_result_synced';
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS attempt_id uuid REFERENCES public.test_attempts(id) ON DELETE CASCADE;

CREATE INDEX IF NOT EXISTS idx_notifications_attempt_id
  ON public.notifications(attempt_id) WHERE attempt_id IS NOT NULL;

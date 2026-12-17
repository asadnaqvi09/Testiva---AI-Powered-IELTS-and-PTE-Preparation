-- 010: "Edited" label for community posts. Additive and safe to re-run.
ALTER TABLE posts ADD COLUMN IF NOT EXISTS edited_at TIMESTAMPTZ;

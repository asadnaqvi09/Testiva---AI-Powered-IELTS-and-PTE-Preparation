-- 009: pinned (announcement) posts. Additive and safe to re-run.
ALTER TABLE posts ADD COLUMN IF NOT EXISTS pinned_at TIMESTAMPTZ;
CREATE INDEX IF NOT EXISTS idx_posts_pinned_at ON posts (pinned_at) WHERE pinned_at IS NOT NULL;

-- 013: saved (bookmarked) lessons. Additive and safe to re-run.
CREATE TABLE IF NOT EXISTS lesson_bookmarks (
  user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  exam       TEXT NOT NULL,
  section    TEXT NOT NULL,
  lesson_key TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, exam, section, lesson_key)
);

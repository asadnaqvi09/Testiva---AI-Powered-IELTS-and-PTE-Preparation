-- 012: lesson progress + last visited section for Preparation. Additive and safe to re-run.
CREATE TABLE IF NOT EXISTS lesson_progress (
  user_id      UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  exam         TEXT NOT NULL,
  section      TEXT NOT NULL,
  lesson_key   TEXT NOT NULL,
  completed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, exam, section, lesson_key)
);

CREATE TABLE IF NOT EXISTS prep_section_visits (
  user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  exam       TEXT NOT NULL,
  section    TEXT NOT NULL,
  visited_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, exam, section)
);

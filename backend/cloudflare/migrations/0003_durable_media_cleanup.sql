-- Durable, retryable cleanup for individual R2 media objects.
-- Existing migrations are immutable; this migration only adds lifecycle metadata.

ALTER TABLE cleanup_jobs ADD COLUMN lease_until TEXT;

CREATE TABLE IF NOT EXISTS media_cleanup_jobs (
  id TEXT PRIMARY KEY,
  couple_id TEXT NOT NULL,
  object_key TEXT NOT NULL UNIQUE,
  requested_by TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('pending', 'processing', 'completed')),
  attempts INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  next_attempt_at TEXT,
  lease_until TEXT,
  completed_at TEXT,
  last_error TEXT
);

CREATE INDEX IF NOT EXISTS media_cleanup_jobs_pending
  ON media_cleanup_jobs(status, next_attempt_at, updated_at)
  WHERE status <> 'completed';

CREATE INDEX IF NOT EXISTS media_cleanup_jobs_by_couple
  ON media_cleanup_jobs(couple_id, status);

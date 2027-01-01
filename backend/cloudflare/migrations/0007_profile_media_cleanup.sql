-- Durable, retryable cleanup for replaced or removed personal profile avatars.

CREATE TABLE IF NOT EXISTS profile_media_cleanup_jobs (
  id TEXT PRIMARY KEY,
  owner_user_id TEXT NOT NULL,
  object_key TEXT NOT NULL UNIQUE,
  status TEXT NOT NULL CHECK (status IN ('pending', 'processing', 'completed')),
  attempts INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  next_attempt_at TEXT,
  lease_until TEXT,
  completed_at TEXT,
  last_error TEXT
);

CREATE INDEX IF NOT EXISTS profile_media_cleanup_jobs_pending
  ON profile_media_cleanup_jobs(status, next_attempt_at, updated_at)
  WHERE status <> 'completed';

CREATE INDEX IF NOT EXISTS profile_media_cleanup_jobs_by_owner
  ON profile_media_cleanup_jobs(owner_user_id, status);

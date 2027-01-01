-- Bind refresh sessions to the account credential version at issuance.
-- A refresh token from before password reset/change cannot mint a newer access token.
ALTER TABLE sessions
  ADD COLUMN auth_version INTEGER NOT NULL DEFAULT 0 CHECK (auth_version >= 0);

CREATE INDEX IF NOT EXISTS sessions_user_version_active
  ON sessions(user_id, auth_version, expires_at)
  WHERE revoked_at IS NULL;

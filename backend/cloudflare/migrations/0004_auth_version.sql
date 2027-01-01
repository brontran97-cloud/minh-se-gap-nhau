-- Increment this version to revoke all previously issued access tokens.
-- Existing JWTs without this claim remain valid as version zero until their short expiry.
ALTER TABLE users
  ADD COLUMN auth_version INTEGER NOT NULL DEFAULT 0 CHECK (auth_version >= 0);

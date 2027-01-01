# Production Release Runbook — Mình Sẽ Gặp Nhau

Status: **PREPARED — NOT AUTHORIZED / NOT EXECUTED**
Environment: Cloudflare production
Worker: `minh-se-gap-nhau-api`
D1: `minh-se-gap-nhau-db`
Active PR: #2 (Draft, unmerged)
Date: 2027-01-01

## Release policy

This runbook is preparation only. No production D1 migration or Worker deployment is authorized by creating this document. Execute only after:
1. Current branch CI is green.
2. Two-device/provider acceptance and hosted failure-injection gates are reviewed.
3. Owner explicitly approves the production release.
4. A backup and rollback plan is captured.

## Observed production baseline (read-only, 2027-01-01)

D1 database ID: `31deb9ef-2ca3-4a4f-81fc-b19fdda56648`.

- 16 tables are present.
- `cleanup_jobs.lease_until` is absent.
- `media_cleanup_jobs` is absent.
- `profile_media_cleanup_jobs` is absent.
- `users.auth_version` is absent.
- `sessions.auth_version` is absent.
- `couple_members_max_two` INSERT trigger is present.
- Couple member reactivation UPDATE trigger is absent.
- Existing historical reunion/relationship/audit triggers are present.
- Counts of users, couples, memberships, Moments, invitations and audit events were zero.
- No `d1_migrations` table was visible in `sqlite_master`; migration history must be reconciled from schema artifacts before using Wrangler migrations.

The remote schema therefore does not contain migrations 0003–0007. Do not deploy the current Worker before those changes are applied.

## Phase 0 — preflight and baseline capture

1. Verify account, Worker, D1 ID and R2 bucket from Cloudflare dashboard/API. Never infer a database from its name alone.
2. Read current Worker deployment/version, Worker bindings, Cron schedule and Rate Limiting bindings.
3. Export a D1 backup using the documented Wrangler D1 export command for the installed Wrangler version. Store the dump in approved private storage outside the repository; do not commit backup data.
4. Record the D1 schema snapshot:
   - `PRAGMA table_info(cleanup_jobs)`
   - `PRAGMA table_info(users)`
   - `PRAGMA table_info(sessions)`
   - `SELECT name,sql FROM sqlite_master WHERE type='trigger'`
   - `SELECT name FROM sqlite_master WHERE type='table'`
5. Record row counts for all user/shared tables and inspect any non-zero results before migration.
6. Compare current production objects to all migration files 0001–0007. No `d1_migrations` ledger was observed. Migrations 0001/0002 use `CREATE TABLE/INDEX/TRIGGER IF NOT EXISTS` and contain no data backfill, but rehearse their re-run against a disposable copy and verify object definitions before allowing Wrangler to create the ledger and record them. Never manually mark migrations applied without schema proof.
7. Confirm additive migrations 0003–0007 against the baseline:
   - 0003 adds `cleanup_jobs.lease_until`, creates `media_cleanup_jobs` and indexes.
   - 0004 adds `users.auth_version`.
   - 0005 adds `sessions.auth_version` and its active-session index.
   - 0006 adds the couple-member reactivation trigger.
   - 0007 creates `profile_media_cleanup_jobs` and its owner/status indexes for retryable profile avatar deletion.
8. Run the same migration sequence against a fresh local D1 and a disposable staging D1; compare schemas and run the Worker integration suite.

## Phase 1 — apply schema (owner-approved release step only)

1. Verify branch/PR head and completed CI status. Do not deploy a different commit than the one reviewed.
2. Verify the backup exists and is readable.
3. Reconcile the absent migration ledger with Cloudflare's documented D1 migration workflow. If 0001/0002 cannot be safely re-applied, create a reviewed baseline reconciliation procedure; do not manually mark migrations applied without schema proof.
4. Apply migrations in order, using the confirmed database ID and current Wrangler CLI:
   - `0001_initial.sql`
   - `0002_google_oauth.sql`
   - `0003_durable_media_cleanup.sql`
   - `0004_auth_version.sql`
   - `0005_session_auth_version.sql`
   - `0006_member_reactivation_guard.sql`
   - `0007_profile_media_cleanup.sql`
5. Read back columns, tables, indexes, and triggers. Verify all expected objects before deploying Worker code.
6. Run a controlled D1 acceptance query/test after schema changes.

## Phase 2 — Worker deployment (owner-approved release step only)

1. Confirm secret values are set via Cloudflare secret bindings; never put `JWT_SECRET`, Google Client Secret or email credentials in Git.
2. Confirm `DB`, `MEDIA`, `REALTIME`, `AUTH_IP_LIMITER` and `AUTH_IDENTITY_LIMITER` bindings target the correct production resources.
3. Confirm Cron `*/5 * * * *`, Durable Object class/SQLite migration compatibility, workers.dev/custom domain and observability.
4. Run `npm run build` and `npm run deploy -- --dry-run`.
5. Deploy only the approved commit using the current Wrangler configuration.
6. Read back Worker version/deployment, bindings, Cron, and secrets presence (never secret contents).

## Phase 3 — post-deploy smoke tests

- `GET /health` returns 200.
- Unauthenticated `GET /v1/me` returns 401.
- Auth route throttling returns 429 when test threshold is reached.
- Login, refresh, logout and password reset/change reflect auth_version rules.
- Private Moment media requires exact active metadata; deleted Moment returns 404 even while cleanup is pending.
- Invitation token can be redeemed once; replay/expired token denied.
- Moment upload/delete and per-object cleanup retry work.
- Profile avatar replacement/removal changes the canonical D1 pointer and creates an owner-scoped cleanup job in the same D1 batch.
- Profile avatar R2 deletion failure remains pending and succeeds on retry; repeated delete returns `202` until no outstanding owner jobs remain.
- A cleanup job never deletes an avatar that is still the current D1 `avatar_key`.
- Unlink clears shared rows and the couple Moments R2 prefix while preserving personal accounts and avatar objects.
- Cron and manual retry complete pending couple, Moment and profile-avatar cleanup jobs.

Use disposable/test accounts only. Do not use real user photos as test fixtures.

## Rollback strategy

- Migrations 0003–0006 are additive. Do not try to reverse them by dropping columns/tables/triggers during an incident.
- If the new Worker fails, roll Worker traffic back to the recorded previous stable Worker version using the supported Cloudflare deployment rollback mechanism for the current account/tool version.
- Keep additive D1 schema in place while the previous Worker version is serving; older Worker code should ignore extra columns/tables/triggers.
- Restore D1 from the pre-migration export only if data corruption is confirmed and after assessing any writes that occurred post-backup. Restoring a backup can discard new data; owner approval is required.
- Preserve incident logs and the failed deployment version for diagnosis.

## Stop conditions

Stop without deployment if:
- D1 target ID differs from the recorded production ID.
- Migration baseline cannot be reconciled safely.
- Any pre-existing schema artifact conflicts with a migration.
- CI is not green for the exact source commit.
- backup is missing or unreadable.
- OAuth/email secrets/capabilities are unavailable for required live tests.
- owner approval is absent.

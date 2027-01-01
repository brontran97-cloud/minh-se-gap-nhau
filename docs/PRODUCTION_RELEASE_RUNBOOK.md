# Production Release Runbook — Mình Sẽ Gặp Nhau

Status: **PARTIAL — PRODUCTION D1 MIGRATIONS COMPLETE; WORKER DEPLOYMENT BLOCKED**
Environment: Cloudflare production
Worker: `minh-se-gap-nhau-api`
D1: `minh-se-gap-nhau-db`
Active PR: #2 (Draft, unmerged)
Date: 2027-01-01

## Release policy

The owner explicitly approved production migration and Worker deployment after backup, rehearsal and safety verification. Production D1 migrations 0001–0007 have now been applied and read back. Worker deployment remains blocked by missing production provider/email/rate-limit bindings. Do not deploy until those dependencies are configured and verified.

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

## Phase 0 — backup and staging rehearsal (completed with limitation)

- Verified production Worker and D1 by Cloudflare resource IDs.
- Captured pre-migration Time Travel bookmark `0000006b-00000000-00005153-7ac93d1c3fe919278629152e458ba810`.
- D1-compatible SQL export completed and Cloudflare issued a signed download URL. The file was not downloaded or independently inspected; this is not an independently archived/restore-tested backup.
- Confirmed all 16 application tables were empty before migration.
- Created disposable APAC staging D1 `minh-se-gap-nhau-db-staging` (`c4b8db1b-dc31-4d99-98e7-2357516d6509`).
- Applied source migrations 0001–0007 to staging with representative fixture rows. All migrations succeeded; fixture rows remained; `PRAGMA foreign_key_check` returned no violations.
- Verified cleanup key idempotency, lease/retry scheduling, profile avatar cleanup queue, and the reactivation guard rejecting a third active member.
- The provided `schema-acceptance.sql` could not run verbatim because Cloudflare's SQL API rejects TEMP table creation; equivalent assertions were executed individually.

## Phase 1 — production D1 migration (completed)

- Verified the production schema matched the existing 0001/0002 baseline before mutation.
- Created Wrangler-compatible `d1_migrations` bookkeeping table and recorded 0001/0002 as baseline only after checking their schema artifacts.
- Applied exact source SQL for 0003–0007 sequentially and recorded each migration name.
- Read-back confirms seven ledger entries, `cleanup_jobs.lease_until`, `users.auth_version`, `sessions.auth_version`, `media_cleanup_jobs`, `profile_media_cleanup_jobs`, and `couple_members_max_two_on_activate`.
- Production user/shared row counts remain zero; `PRAGMA foreign_key_check` returned no violations.
- Migrations were applied through the Cloudflare D1 API using exact source SQL; Wrangler CLI `migrations apply` was not run.

## Phase 2 — Worker deployment (BLOCKED; not executed)

Current Worker settings/secrets read-back:
- Present: `JWT_SECRET`, `APPLE_CLIENT_ID`, `APP_ORIGIN`, `GOOGLE_REDIRECT_URI`, D1, R2 and Durable Object bindings.
- Missing: `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, email sending binding `EMAIL`, `EMAIL_FROM`, `AUTH_IP_LIMITER` and `AUTH_IDENTITY_LIMITER`.
- Worker source explicitly fails closed for Google OAuth without its client ID/secret and for email registration/password reset without email delivery configuration.
- The current production Worker remains an older version; no new Worker deployment was attempted.

Owner dependencies required before deployment:
1. Configure Google OAuth Client ID and Client Secret as Cloudflare Worker bindings/secrets.
2. Configure a verified transactional email sending binding and `EMAIL_FROM`.
3. Ensure `AUTH_IP_LIMITER` and `AUTH_IDENTITY_LIMITER` are present in the deployed Worker version.
4. Use the current reviewed feature-branch source and a verified deployment path; never expose credentials in Git or chat.
5. Read back all bindings and secret names before deployment, then run post-deploy smoke tests.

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

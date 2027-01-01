# Cloudflare backend

This directory contains the active backend for Mình Sẽ Gặp Nhau. Supabase is not used by this branch.

## Deployed resources

- Worker: `minh-se-gap-nhau-api`
- D1: `minh-se-gap-nhau-db` (APAC location hint)
- R2: `minh-se-gap-nhau-media` (private bucket)
- Durable Object: one `CoupleRealtimeRoom` per couple
- Cron: `*/5 * * * *` for cleanup retry and expired authentication artifact pruning

## Deployment configuration

`wrangler.jsonc` is the source of truth for the deployed Worker name, account, compatibility date, observability, D1/R2 bindings, Durable Object binding, declarative SQLite class export and five-minute Cron Trigger. Public vars match the live Worker settings. Secrets such as `JWT_SECRET` and any future OAuth client secret must be configured with `wrangler secret put`; never add them to this file.

The live Worker already has the SQLite-backed `CoupleRealtimeRoom` namespace. The config uses the declarative `exports` lifecycle entry to describe that existing class; do not add a new-class migration or change its storage backend.

Commands:
- `npm run dev` — local Worker.
- `npm run deploy -- --dry-run` — validate and bundle without deploying.
- `npm run deploy` — deploy only after review and acceptance.
- `npm run db:migrate:local` — apply migrations to local D1.
- `npm run db:migrate:remote` — apply migrations to the remote D1 database; run only as an approved release step.

## Local setup

1. Install dependencies with `npm install`.
2. Apply all SQL files in `migrations/` to a local D1 database, in lexical order.
3. Configure Worker bindings and secrets in the local/deployment environment.
4. Run `npm run typecheck` and `npm run build`.

Required bindings:

- `DB`: D1 database `minh-se-gap-nhau-db`.
- `MEDIA`: private R2 bucket `minh-se-gap-nhau-media`.
- `REALTIME`: Durable Object namespace for `CoupleRealtimeRoom`.
- `AUTH_IP_LIMITER`: Cloudflare Rate Limiting binding keyed by request path and `CF-Connecting-IP`.
- `AUTH_IDENTITY_LIMITER`: Cloudflare Rate Limiting binding keyed by SHA-256 of normalized email/identity.
- `JWT_SECRET`: secret text with at least 32 random bytes.
- `APPLE_CLIENT_ID`: Apple Sign In audience / bundle identifier.
- `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `GOOGLE_REDIRECT_URI`: Google OAuth Authorization Code + PKCE.
- `EMAIL`, `EMAIL_FROM`, `APP_ORIGIN`: email verification and password recovery delivery.

Never expose Worker secrets or provider credentials to the iOS app or source control.

## API surface

- `GET /health`
- `POST /v1/auth/register`, `POST /v1/auth/login`, `POST /v1/auth/apple`
- `GET /v1/auth/google/start`, `GET /v1/auth/google/callback`, `POST /v1/auth/google/exchange`
- `POST /v1/auth/refresh`, `POST /v1/auth/logout`, `POST /v1/auth/verify-email`
- `POST /v1/auth/password-reset/request`, `POST /v1/auth/password-reset/complete`, `POST /v1/auth/password/update`
- `GET/PATCH /v1/me`, `POST/DELETE /v1/me/avatar`
- `POST /v1/couples`, `GET/DELETE /v1/couples/me`
- `POST /v1/invitations`, `POST /v1/invitations/redeem`
- `GET/PUT /v1/reunion`, `GET/PUT /v1/relationship`, `GET /v1/history`
- `GET/POST /v1/moments`, `DELETE /v1/moments/:id`, `GET /v1/media/:key`
- `GET /v1/realtime` (authenticated WebSocket)
- `POST /v1/cleanup/retry`

All couple-scoped routes derive membership from the authenticated user. The client cannot select an arbitrary couple ID to access another space.

## Authentication and privacy controls

- New passwords are stored using PBKDF2-HMAC-SHA256 with 600,000 iterations, a random 16-byte salt and a 32-byte derived key. Existing 120,000-iteration hashes remain verifiable and are upgraded on successful login.
- Password reset/change increments the account auth_version and revokes refresh sessions. Each authenticated request compares the JWT version with D1, invalidating previously issued access tokens immediately.
- Each refresh-session row stores the auth_version at issuance. Refresh rotation atomically requires the session version to match the current account version and inserts the replacement session only while that version remains current.
- Registration uses a generic accepted response to avoid disclosing existing email addresses. Unknown-account login performs a fixed-cost dummy KDF.
- Auth requests use Cloudflare Rate Limiting bindings: 30 requests/minute per route/IP and 5 requests/minute per hashed identity for registration, login and password-reset requests. Counters are approximate and location-scoped; they are an abuse-control layer, not a strict global quota.
- Private Moment media requires a current, non-deleted D1 Moment record and active couple membership. Profile media requires the current avatar key and the owner or active partner membership.
- Google sign-in is Authorization Code + PKCE with one-time state, nonce and exchange code; the direct nonce-free ID-token endpoint has been removed.
- Email verification and password-reset tokens are consumed with conditional D1 updates so only one request can redeem each token.

See docs/SECURITY_REVIEW.md for the findings, evidence, residual risks and remaining release gates. This is a self-review, not an independent penetration test.

## Known implementation boundaries

- Email/password registration and recovery fail closed until a working verified sender is configured. Check current Cloudflare Email Service plan and recipient restrictions before enabling public registration.
- Apple Sign In source is implemented; App ID capability and a live identity-token test remain release gates.
- Google OAuth Authorization Code + PKCE source is implemented; owner-supplied Google OAuth credentials and a live callback test remain release gates.
- Worker URL is `https://minh-se-gap-nhau-api.brontran97.workers.dev`. The workers.dev subdomain has been enabled; HTTP health and authenticated runtime flows still require independent verification.
- Latest complete application-source CI #469 (run ID `53112055820`, commit `becd514`) passed both jobs: 16 Node unit tests, 8 Workerd files / 25 tests, Worker type-check/build, Wrangler dry-run, and iOS Simulator build with 40 XCTest / 0 failures. PR-head CI #472 (run ID `53112571871`) passed both Cloudflare verification and iOS build/test on commit `9e28252` after a workflow-only concurrency change. These are Workerd/local tests, not hosted Cloudflare failure-injection or two-device acceptance.
- Two-account/two-device synchronization, R2 media privacy and unlink/retry acceptance tests are not yet complete.


## Media lifecycle architecture

The current implementation follows a couple-scoped media lifecycle:

- `src/index.ts` is the Worker composition root and owns authenticated HTTP routes.
- `CoupleRealtimeRoom` serializes Moment create/delete, upload-intent recovery and unlink-close operations for one couple.
- `src/media-cleanup.ts` owns the D1 cleanup outbox, R2 deletion, lease claims and retry orchestration.
- `src/cleanup-policy.ts` owns deterministic lease duration and bounded exponential retry backoff.
- `migrations/0003_durable_media_cleanup.sql` adds per-object cleanup jobs and reclaimable leases.
- `migrations/0004_auth_version.sql` adds account access-token version invalidation.
- `migrations/0005_session_auth_version.sql` binds refresh sessions to the account auth version, fencing password-reset/refresh races.
- `migrations/0006_member_reactivation_guard.sql` enforces the two-active-member cap on reactivation UPDATE operations.
- `migrations/0007_profile_media_cleanup.sql` adds durable, owner-scoped cleanup jobs for replaced or removed profile avatars.
- `tests/schema-acceptance.sql` validates D1 schema, object-key idempotency, lease claims and retry scheduling.
- `tests/cleanup-policy.test.ts` validates lease and retry policy.

Moment uploads persist a Durable Object write-ahead intent before the R2 write. The DO alarm checks D1 before deciding whether an R2 object is committed or must be removed. Moment deletion writes a D1 cleanup job atomically with the soft-delete, attempts R2 deletion immediately and retries failed deletes with a lease and backoff. Unlink closes the couple media gate before deleting shared D1 rows and sweeping only the couple Moments prefix. Profile avatar replacement/removal uses a separate owner-scoped D1 cleanup queue: the canonical avatar_key is changed in the same D1 batch that creates the cleanup job, a cleanup worker retains any object still referenced by the current profile, and failed R2 deletion is retried with a lease and backoff. Couple unlink never sweeps personal profile avatar keys.

Architecture patterns were adapted from the MIT-licensed [D1 + R2 starter](https://github.com/j-256/d1-r2-starter-wrangler): service boundaries, separation of metadata from binary storage, compensating actions and failure-oriented tests. No source files were copied.

Before deployment, apply migrations in order and run `npm run typecheck`, `npm test` and the SQLite migration acceptance step in CI. The currently deployed Worker has not yet received this latest source revision.


## Production migration boundary

A read-only inspection of production D1 on 2027-01-01 returned 16 existing tables. It did not contain `media_cleanup_jobs` or `profile_media_cleanup_jobs`; `users` did not contain `auth_version`; `sessions` did not contain `auth_version`; and the couple-members reactivation trigger was absent. Counts for user accounts, couples, memberships, Moments, invitations and audit events were all zero.

Therefore production currently has the pre-hardening schema (migrations 0001–0002); migrations 0003–0007 are source-only. Do not deploy the Worker bundle that depends on these columns/tables/triggers until migrations are applied in order under an approved release plan. Do not treat the older deployed Worker health response as proof of the latest source revision.

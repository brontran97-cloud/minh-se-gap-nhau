# Implementation Status — Mình Sẽ Gặp Nhau

Last reviewed: 2027-01-01
Active PR: #2 (Draft, open, unmerged)
Branch: `feature/cloudflare-backend`
Review: source review and CI evidence; security review is SELF-REVIEW ONLY.

## Product scope

Native SwiftUI app for exactly two partners:
- Independent Apple/Google/email account and profile per person.
- One active couple per account; at most two active members.
- Single-use invitation with expiry and SHA-256 token hash at rest.
- Shared reunion date, relationship start date, history and calendar milestones.
- Camera-first private Moments with captions and optional place label.
- Realtime updates via one Durable Object room per couple.
- Explicit unlink with shared-data deletion and couple-scoped R2 media cleanup.
- Local-only mode remains available when Cloudflare is not configured.
- Free MVP; no Premium/subscription/paywall/ads.

## Current architecture

- Cloudflare Worker: `minh-se-gap-nhau-api`.
- D1: `minh-se-gap-nhau-db`, APAC location hint.
- R2: `minh-se-gap-nhau-media`, private bucket.
- Durable Object: `CoupleRealtimeRoom`, existing SQLite-backed namespace.
- Cron: `*/5 * * * *`.
- Wrangler config: `backend/cloudflare/wrangler.jsonc`.
- Supabase SDK/config/backend source removed from this branch.

## Implemented in feature-branch source

- [x] Workers API for email/password, Apple identity-token validation and Google Authorization Code + PKCE.
- [x] D1 migrations 0001–0007 in source.
- [x] Personal avatar replacement/removal uses a dedicated retryable D1/R2 cleanup queue, guarded by the canonical D1 avatar_key.
- [x] One active couple/account and maximum-two-member database guards, including membership reactivation.
- [x] Durable per-object R2 cleanup jobs with unique keys, leases, attempt counter and bounded exponential retry.
- [x] Couple-scoped serialization, Durable Object upload write-ahead intents and alarm recovery.
- [x] Realtime `couple_unlinked` invalidation after unlink.
- [x] Private media reads tied to current non-deleted D1 Moment rows and active membership; avatar reads tied to current D1 avatar key and owner/active-partner membership.
- [x] Auth IP/route and hashed-identity rate limits, fail-closed behavior if unavailable.
- [x] PBKDF2-SHA256 600,000 iterations for new hashes; legacy 120,000 hashes remain verifiable and upgrade on successful login.
- [x] Generic registration response and fixed-cost dummy KDF for unknown-account login.
- [x] Atomic one-time email verification/reset token claims.
- [x] OIDC algorithm, issuer, subject, audience/azp and temporal-claim validation; nonce/PKCE/state and provider timeouts.
- [x] Account access-token version invalidation after password reset/change.
- [x] Refresh sessions carry auth_version; refresh consumption and next-session insert are fenced by the current account version.
- [x] iOS auth copy/error handling and local sign-out after password change.
- [x] Security review, media lifecycle ADR, updated backend README and 100x checkpoint.

## Latest CI evidence

### Latest complete application-source CI #469 — run ID 53112055820

Validated code commit: becd51447c9f1ad219242746f6fa273b270ba15d.

Cloudflare verify job:
- Dependency audit: **0 vulnerabilities**.
- Worker TypeScript type-check: **PASSED**.
- Node unit tests: **16 passed**.
- Workerd D1/R2/Durable Object integration: **8 files, 25 tests passed**.
- Worker bundle build and Wrangler dry-run: **PASSED**.

iOS job:
- XcodeGen and WidgetKit metadata validation: **PASSED**.
- iOS Simulator build: **PASSED**.
- XCTest: **40 tests, 0 failures; TEST SUCCEEDED**.

### Current PR-head CI #472 — run ID 53112571871

Current branch head: 9e28252a1ce0b433501b29ef2a0eff632682954a. The only commit after the tested application source modifies the GitHub Actions concurrency key in `.github/workflows/ios-build.yml`; no Swift, Worker, migration or test source changed. CI #472 passed both Cloudflare verification and iOS build/test on this exact PR head. Cloudflare passed 8 Workerd files / 25 tests; iOS passed 40 XCTest with 0 failures.

### Verification boundaries

Workerd tests run against simulated D1/R2/Durable Object bindings with controlled fixtures. They do not constitute hosted Cloudflare failure-injection, real OAuth/email provider checks or two-device acceptance.
## Production D1 read-back — 2027-01-01

Read-only inspection of the production D1 database confirmed:
- 16 tables exist; `media_cleanup_jobs` is absent.
- `users.auth_version` is absent.
- `sessions.auth_version` is absent.
- The only couple-members trigger is the INSERT max-two guard; the UPDATE reactivation guard is absent.
- Counts for users, couples, couple_members, moments, invitations and audit_events are zero.

Therefore:
- Migrations 0001–0002 are present in the production schema.
- Migrations 0003–0007 exist in source but have NOT been applied to production.
- No user accounts, couples, invitations, Moments or audit events currently exist in production D1.

## Deployed Worker state

- workers.dev was enabled and read back previously.
- The older deployed Worker returned HTTP 200 at `GET /health` and HTTP 401 `authentication_required` at unauthenticated `GET /v1/me`.
- These smoke checks apply to the older deployed version, not the current branch source.
- Current feature-branch Worker build has NOT been deployed.
- Current rate-limit bindings have NOT been read back in production.

## P0 — Current CI

Cloudflare side of run #395 passed. iOS Simulator build passed; XCTest is still awaiting final result. P0 is **DONE** for source commit `c29b320680c7d0108e0af249a93b7a68284b127e` based on complete green CI #434.

## P1 — Security

Source hardening is implemented for password storage, account enumeration, OIDC validation, rate limiting, one-time tokens, private media authorization, access-token versioning and refresh-token fencing.

Still required:
- Final XCTest and re-run if needed.
- Live 429/read-back verification for deployed Rate Limiting bindings.
- Hosted R2 failure and interrupted upload/unlink tests.
- Apple/Google provider tests and verified email delivery.
- Independent penetration test or external security review.

See `docs/SECURITY_REVIEW.md`. It is a self-review, not an independent audit.

## P2 — Data integrity

Workerd integration suite now covers:
- One active couple per account.
- Maximum two active couple members on INSERT and reactivation.
- Idempotent reunion and relationship history.
- R2 cleanup, private media authorization, deleted Moment denial and upload-intent recovery.
- Access-token invalidation after password change and stale refresh-token fencing.

The latest Cloudflare verification passed these tests in run #395. Still required: hosted invite concurrency, R2 failure injection, process interruption and upload/unlink concurrency acceptance.

## P3 — Two accounts / two physical iPhones

NOT RUN. Requires two physical iPhones, two separate test accounts, live Apple/Google provider setup and a verified transactional email sender.

## P4 — Production migration / deployment

NOT RUN. Remote D1 migrations 0003–0007 are not applied and the latest Worker is not deployed. A production migration/deployment runbook and rollback plan are required; apply/deploy only after explicit owner approval.

## P5 — Remaining product completion

Not implemented end-to-end:
- Push notifications and reminder delivery.
- Universal Links / associated domains.
- TestFlight signing and App Store submission.
- Physical-device camera, accessibility, offline and reconnect QA.
- Operational alerting and cost monitoring.

## Owner-provided dependencies

1. Apple Developer capability and live Apple Sign In test for bundle ID `vn.brontran.minhsegapnhau`.
2. Google OAuth Client ID and Client Secret.
3. Verified transactional email sender/domain.
4. Two physical iPhones and two separate test accounts.
5. Explicit approval before production D1 migration and Worker deployment.

## Operational safeguards and honesty

- Do not merge PR #2 or modify `main` without explicit authorization.
- Do not deploy source that has not passed current CI.
- Do not report unlink complete until R2 deletion is confirmed.
- Cloudflare Rate Limiting is approximate and location-scoped, not a strict global quota.
- Do not claim current-branch runtime behavior from older deployed Worker smoke tests.
- Two files (`password-hasher.ts` and `datetime-validation.ts`) were briefly created on the default branch because file-create calls omitted the feature branch, then deleted. Read-back confirmed both absent; add/delete commits remain in default history. No PR merge or production deploy occurred; do not rewrite history without approval.

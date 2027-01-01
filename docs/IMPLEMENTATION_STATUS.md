# Implementation Status — Mình Sẽ Gặp Nhau

Last reviewed: 2027-01-01
Active PR: #2 (Draft, unmerged)
Branch: `feature/cloudflare-backend`
Review type: source review and CI evidence; not an independent security audit.

## Product scope

Native SwiftUI iOS app for exactly two partners:
- Independent Apple/Google/email account and profile per person.
- One active couple per account; maximum two active members.
- Single-use invitation with expiry and SHA-256 token hash at rest.
- Shared reunion date, relationship start date, history and calendar milestones.
- Camera-first private Moments with captions and optional place label.
- Realtime updates via one Durable Object room per couple.
- Explicit unlink with deletion of shared data and couple-scoped R2 media.
- Local-only mode remains available when Cloudflare is not configured.
- MVP is free, with no Premium/subscription/paywall/ads.

## Backend architecture

- Cloudflare Workers API: `minh-se-gap-nhau-api`.
- D1: `minh-se-gap-nhau-db` (APAC location hint).
- R2: `minh-se-gap-nhau-media` (private bucket).
- Durable Object: `CoupleRealtimeRoom` (existing SQLite-backed namespace).
- Cron: `*/5 * * * *` for cleanup retry and expired auth artifact pruning.
- Wrangler source of truth: `backend/cloudflare/wrangler.jsonc`.
- Supabase SDK/config/backend source have been removed from this branch.

## Implemented in current source

- [x] Workers API for email/password, Apple identity-token validation and Google Authorization Code + PKCE.
- [x] D1 schemas/migrations 0001–0004 in source.
- [x] D1 uniqueness/trigger constraints for one active couple/account and at most two members/couple.
- [x] Durable per-object R2 cleanup jobs with idempotency, leases, attempt counter and exponential retry.
- [x] Couple-scoped serialization, Durable Object upload write-ahead intents and alarm recovery.
- [x] Realtime `couple_unlinked` invalidation event after unlink.
- [x] Private media reads now require matching active D1 Moment metadata or current avatar metadata plus owner/active-partner authorization.
- [x] Auth IP/route and hashed-identity rate limiting; fail-closed behavior if the binding is unavailable.
- [x] PBKDF2-SHA256 600,000 iterations for new hashes, legacy 120,000 verification and login-time migration.
- [x] Generic registration acceptance response and fixed-cost dummy password derivation for unknown login accounts.
- [x] Atomic single-use email verification/reset token claims.
- [x] OIDC algorithm, issuer, subject, audience/azp and temporal-claim validation; JWKS/token-exchange timeouts.
- [x] Account auth_version check in the authenticated-request path; password reset/change increments it and revokes refresh sessions.
- [x] iOS UI copy for non-enumerating registration, auth throttling/provider failures and local sign-out after password change.
- [x] Wrangler config includes D1/R2/DO, Cron, Smart Placement, observability and two rate-limit bindings.
- [x] Security review, media lifecycle ADR and updated backend setup documentation.

## Verification evidence

### Confirmed CI snapshots

- CI #324 (run ID `53087123838`, commit `2055b387...`) passed both Cloudflare verification and iOS Simulator/XCTest.
- CI #350 (run ID `53092147361`, commit `f9e57457...`) completed successfully after the first security hardening pass.
- CI #375 (run ID `53093692355`, commit `f56d7667...`) completed Cloudflare verification successfully; the iOS build/XCTest job was still running at the last captured poll.
- CI #376 (run ID `53093805459`, current data-integrity test snapshot `a71720b5...`) was pending at the last status read. Its final result is NOT YET VERIFIED.

### Previously deployed runtime snapshot

- Cloudflare API read-back confirmed workers.dev enabled.
- The then-deployed Worker returned HTTP 200 from `GET /health`.
- The then-deployed protected `GET /v1/me` returned HTTP 401 `authentication_required` without a bearer token.
- These smoke checks apply to the older deployed Worker version, not the current branch source.

### D1 production state

- Migrations 0001 and 0002 were applied to the production D1 database previously.
- Migrations 0003 (durable media cleanup) and 0004 (auth_version) are source-only and have NOT been applied to remote D1.
- No user accounts, couples or Moments existed in the last verified D1 read.

## P0 — Current CI

- P0 baseline CI was completed successfully in run #324.
- Current security/data-integrity commits require the final result of run #376 and the iOS XCTest job before P0 is considered closed for the newest revision.

## P1 — Security hardening

Source remediation is implemented for auth rate limits, password hashing, account enumeration, OIDC validation, one-time tokens, private media authorization and password-change access-token revocation.

Still required:
- CI #376 pass.
- Verify live rate-limit bindings after an approved deployment; Cloudflare counters are approximate and location-scoped.
- Hosted injection tests for R2 deletion failures and interrupted upload/unlink.
- Live Apple/Google provider tests and verified email delivery.
- Independent security review / penetration test.
- Two-device and physical-device tests.

Full finding register: `docs/SECURITY_REVIEW.md`.

## P2 — Data integrity

Added workerd/D1 tests for:
- One active couple per user.
- Maximum two active members per couple.
- Idempotent reunion-history operations.
- Idempotent relationship-history operations.
- Durable R2 cleanup, media access denial after Moment deletion and upload-intent recovery.
- Access-token version invalidation after password change.

These newest tests await CI #376.

Still required: hosted concurrent invite redemption, upload/unlink race, retry after worker interruption, and failure injection with disposable Cloudflare resources.

## P3 — Two-account/two-device acceptance

NOT RUN. Requires two separate accounts, two physical iPhones, configured provider credentials and a verified email sender. Do not claim realtime/profile/Moment/unlink E2E as complete until evidence is captured.

## P4 — Production migration and deployment

NOT RUN. Do not apply migrations 0003/0004 or deploy the latest Worker until CI is green and owner release approval is explicit. Preserve a rollback plan and read back Worker version, bindings and D1 migration state after deployment.

## P5 — Product completion

Not implemented end-to-end:
- Push notifications and reminder delivery.
- Universal Links / full domain association.
- Production provider setup, TestFlight signing and App Store release workflow.
- Physical-device camera/accessibility and offline/reconnect QA.

## Blockers requiring owner resources

1. Apple Developer capability and live Apple Sign In verification.
2. Google OAuth Client ID and Client Secret in the owner’s Google Cloud project.
3. Verified transactional email sender/domain.
4. Two physical iPhones and two separate test accounts.
5. Owner approval for production D1 migration and Worker deployment.

## Operational safeguards

- Do not merge PR #2 or modify `main` without explicit authorization.
- Do not deploy a source revision that has not passed current CI.
- Do not report complete unlink until R2 deletion has been confirmed.
- Do not describe approximate Cloudflare rate limits as a strict global quota.
- Treat all live provider/device checks as NOT RUN until captured.

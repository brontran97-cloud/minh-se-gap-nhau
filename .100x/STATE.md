# 100x Project State — Mình Sẽ Gặp Nhau

- Project ID: MSGN-IOS
- Run ID: MSGN-20270101-02
- Status: PARTIAL / CONTINUING — application-source CI fully green; hosted, two-device and production-release gates remain
- Repository: https://github.com/brontran97-cloud/minh-se-gap-nhau
- Active branch: `feature/cloudflare-backend`
- Base branch for PR #2: `feature/relationship-moments`
- PR #2: https://github.com/brontran97-cloud/minh-se-gap-nhau/pull/2
- PR state: Draft, open, unmerged
- Latest application-source full-green snapshot: `becd51447c9f1ad219242746f6fa273b270ba15d` (CI #469, 25 Workerd / 40 XCTest). Workflow-only successor `9e28252a1ce0b433501b29ef2a0eff632682954a` passed both CI #472 jobs; current branch head is `c8d65cd09acf87a4de938379b0ddd23f821e4e51` (docs-only checkpoint update).
- Last source/doc update: 2027-01-01

## Goal

Deliver a free native SwiftUI iOS app for exactly two partners: independent accounts/profiles, secure pairing, shared reunion/relationship dates and history, private camera-first Moments, realtime synchronization, and complete unlink that removes shared data and couple media while preserving personal accounts/profile avatars.

## Hard constraints

- English source, identifiers, filenames and technical documentation; Vietnamese user-facing copy.
- Preserve existing camera-first Moments and current agreed UX.
- Keep local-only mode usable if Cloudflare is not configured.
- No Premium/paywall/ads/subscriptions.
- No provider secrets or JWT secret in source control.
- Do not merge PR #2 or modify `main` without explicit user instruction.
- Do not deploy Worker or apply remote D1 migrations without explicit release approval.
- Do not claim hosted/two-device behavior from source or workerd-only tests.
- Do not report unlink complete until R2 prefix/object cleanup is confirmed.

## Current architecture

- iOS: SwiftUI, URLSession API client, Keychain refresh-token storage.
- API: Cloudflare Worker `minh-se-gap-nhau-api`.
- D1: `minh-se-gap-nhau-db`, database ID `31deb9ef-2ca3-4a4f-81fc-b19fdda56648`, APAC location hint.
- R2: private bucket `minh-se-gap-nhau-media`.
- Durable Object: `CoupleRealtimeRoom`, existing SQLite-backed namespace.
- Cron: `*/5 * * * *`.
- Worker URL: `https://minh-se-gap-nhau-api.brontran97.workers.dev`.
- Wrangler config: `backend/cloudflare/wrangler.jsonc`.

## Completed / implemented in source

- [x] Cloudflare Workers/D1/R2/Durable Objects migration on the feature branch; Supabase SDK/config/backend source removed from this branch.
- [x] D1 migration 0001 baseline schema and 0002 Google OAuth PKCE.
- [x] D1 unique partial index for one active couple per account and max-two active members trigger.
- [x] D1 migration 0003 durable per-object R2 cleanup outbox, retry leases and backoff.
- [x] D1 migration 0004 account `auth_version`.
- [x] D1 migration 0005 session `auth_version`, to prevent stale refresh token rotation after credential change.
- [x] D1 migration 0006 max-two-members trigger on reactivation UPDATE.
- [x] D1 migration 0007 owner-scoped durable cleanup jobs for personal profile avatars.
- [x] Couple-scoped serialization, durable upload intents, DO alarm recovery, unlink media gate and R2 cleanup retry.
- [x] Private media access tied to current, non-deleted D1 Moment rows and active membership; current avatar key and owner/partner checks for avatars.
- [x] Avatar replacement/removal queues old keys in D1, protects the currently referenced avatar, and retries failed R2 deletion with leases, Cron and authenticated retry.
- [x] Auth abuse controls: route/IP and hashed identity rate limit bindings, generic registration response and fixed-cost dummy KDF for unknown accounts.
- [x] PBKDF2-SHA256 600,000 iterations for new hashes; legacy 120,000 hashes remain verifiable and migrate on successful login.
- [x] OIDC claim validation, Google Authorization Code + PKCE/state/nonce/exchange, bounded provider network timeouts.
- [x] Conditional single-use email verification/reset token consumption.
- [x] Account access-token version invalidation on password change/reset; refresh sessions store matching account version and refresh inserts are fenced by current D1 auth version.
- [x] iOS auth copy/error handling and local sign-out after password update.
- [x] Workerd tests for media lifecycle, private media authorization, access-token invalidation, stale refresh fencing, membership limits/reactivation, and idempotent histories.
- [x] Dependency audit gate; previous four high advisories reduced to zero high/critical by upgrading the Cloudflare Vitest plugin and pinning patched ws 8.23.4.
- [x] Security review and media lifecycle ADR.

## Current verification

### Latest complete application-source CI #469 — run ID 53112055820

Validated application-source commit: becd51447c9f1ad219242746f6fa273b270ba15d.

Cloudflare:
- Dependency audit: **0 vulnerabilities**.
- Worker TypeScript type-check: passed.
- Node unit tests: **16 passed**.
- Workerd D1/R2/Durable Object integration: **8 files, 25 tests passed**.
- Worker bundle build and Wrangler dry-run: passed.

iOS:
- XcodeGen and WidgetKit metadata validation: passed.
- iOS Simulator build: passed.
- XCTest: **40 tests, 0 failures; TEST SUCCEEDED**.

### Workflow-only PR-head CI #472 — run ID 53112571871

Commit: 9e28252a1ce0b433501b29ef2a0eff632682954a. Both Cloudflare verification and iOS build/test jobs completed **SUCCESS**. This commit changes only the GitHub Actions concurrency key; no application, migration or test source changed. Cloudflare passed 25 Workerd tests and iOS passed 40 XCTest with 0 failures.

### Evidence boundaries

- Workerd cleanup failure/retry cases use simulated D1/R2/Durable Object bindings and controlled fixtures; they are not hosted Cloudflare failure-injection tests.
- The latest branch Worker source is not deployed to production.
- Production D1 migrations 0003–0007 are not applied.
- Live Apple/Google/email provider flows and two-physical-iPhone acceptance remain unverified.
- Security review remains self-review only; no independent penetration test has been completed.
## Production D1 read-back — 2027-01-01

Read-only inspection of `minh-se-gap-nhau-db` confirmed 16 existing tables:
`audit_events`, `cleanup_jobs`, `couple_members`, `couples`, `email_tokens`, `invitations`, `moments`, `oauth_codes`, `oauth_states`, `profiles`, `relationship_history`, `relationship_profiles`, `reunion_history`, `reunion_plans`, `sessions`, `users`.

Confirmed:
- `media_cleanup_jobs` absent.
- `profile_media_cleanup_jobs` absent.
- `users.auth_version` absent.
- `sessions.auth_version` absent.
- `couple_members_max_two` INSERT trigger present.
- Couple-member reactivation UPDATE trigger absent.
- Counts for users, couples, couple_members, moments, invitations and audit_events are all zero.
- No visible `d1_migrations` table was found; migration status is inferred from actual schema artifacts.

Therefore remote D1 does NOT have migrations 0003–0007. Latest Worker source remains undeployed.

## Production state — distinguish from source/CI

- Cloudflare resources and Worker exist.
- workers.dev was enabled and the older deployed Worker returned HTTP 200 on `GET /health` and HTTP 401 on unauthenticated `GET /v1/me`.
- Those smoke checks apply to the then-deployed Worker, NOT the latest source revision.
- Remote D1 migrations 0001 and 0002 were applied previously.
- Remote D1 migrations 0003, 0004, 0005, 0006 and 0007 have NOT been applied.
- Latest Worker source has NOT been deployed.
- Latest read-only production D1 queries show zero users, couples, couple_members, Moments, invitations and audit_events.
- No provider credentials or user secrets are stored in this checkpoint.

## Release blockers / owner resources

1. Apple Developer App ID capability and live Sign In token test.
2. Owner Google OAuth Client ID and Client Secret, then live Authorization Code + PKCE callback test.
3. Verified transactional email sender/domain and real mailbox tests; registration/reset remain fail-closed without it.
4. Two real accounts on two physical iPhones for auth, pairing, realtime, media, logout/password reset and unlink.
5. Explicit owner approval before applying remote migrations 0003–0007 and deploying the current Worker.
6. Live hosted R2 failure injection and interrupted upload/unlink race recovery.
7. Independent security review/penetration test; current security review is SELF-REVIEW ONLY.

## Honest incident note

During this conversation an early create-file call omitted the feature branch argument and briefly created `backend/cloudflare/src/password-hasher.ts` on the repository default branch. This was detected and followed by a delete commit; read-back confirmed the file is absent from the default branch. No PR merge or production deploy occurred. The add/delete commits remain in default-branch history. Do not rewrite history without explicit user approval.

## Next actions — single write lane

1. Application-source CI #469 is fully green on `becd514`: 16 Node tests, 25 Workerd tests and 40 XCTest. Workflow-only commit `9e28252` passed both CI #472 jobs.
2. P1/P2: run hosted verification in a disposable Cloudflare environment with actual D1/R2/DO bindings: R2 deletion failures/retries, expired leases after Worker/DO interruption, avatar replacement/deletion, concurrent upload/unlink, invitation replay and rate-limit behavior.
3. P1: verify Apple Sign In, Google Authorization Code + PKCE and transactional email with owner-provided capabilities, credentials and verified sender; obtain independent security review.
4. P3: execute `docs/TWO_DEVICE_ACCEPTANCE.md` using two independent accounts on two physical iPhones once provider/test backend setup is ready.
5. P4: reconcile the missing remote D1 migration ledger, create and verify an external backup, rehearse migrations 0001–0007 on disposable D1, then request explicit owner approval before production migration/deployment.
6. P5: after stable hosted acceptance, finish push notifications/reminders, Universal Links, TestFlight/App Store signing, physical camera/offline/accessibility QA and operational monitoring.
7. Keep PR #2 Draft/unmerged and `main` untouched unless the owner explicitly changes that instruction.
8. Keep this checkpoint, task ledger, resource ledger, evidence log and PR description synchronized with verified GitHub state.
## Resume protocol

In a new conversation, say: **“Tiếp tục Mình Sẽ Gặp Nhau theo checkpoint 100x.”**
First re-read this file and the other `.100x/` files; then verify current GitHub branch head, PR and Actions runs. Do not assume this checkpoint is fresher than live repo state.

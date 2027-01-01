# 100x Project State — Mình Sẽ Gặp Nhau

- Project ID: MSGN-IOS
- Run ID: MSGN-20270101-02
- Status: PARTIAL / P0 ACTIVE — production D1 migrations 0001–0007 applied and read-back verified; Worker deployment is blocked by missing production bindings/provider configuration
- Repository: https://github.com/brontran97-cloud/minh-se-gap-nhau
- Active branch: `feature/cloudflare-backend`
- Base branch for PR #2: `feature/relationship-moments`
- PR #2: https://github.com/brontran97-cloud/minh-se-gap-nhau/pull/2
- PR state: Draft, open, unmerged
- Latest application-source full-green snapshot: `becd51447c9f1ad219242746f6fa273b270ba15d` (CI #470, 25 Workerd / 40 XCTest). Workflow-only PR-head CI #472 passed on `9e28252a1ce0b433501b29ef2a0eff632682954a`; current branch head before this checkpoint update was `0e475c2ee809c729254ef614475f1156962176a1` (CI #478 SUCCESS).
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
- Production D1 migrations 0001–0007 are applied and read-back verified; Worker deployment remains blocked by missing bindings/provider configuration.
- Live Apple/Google/email provider flows and two-physical-iPhone acceptance remain unverified.
- Security review remains self-review only; no independent penetration test has been completed.
## Production D1 migration and read-back — 2027-01-01

Production target was re-verified by Cloudflare API before mutation:
- D1: `minh-se-gap-nhau-db`, ID `31deb9ef-2ca3-4a4f-81fc-b19fdda56648`, APAC.
- All 16 application tables were empty before migration; counts were re-read after migration and remained zero.
- Pre-migration Time Travel bookmark captured: `0000006b-00000000-00005153-7ac93d1c3fe919278629152e458ba810`.
- Cloudflare D1 SQL export completed successfully in D1-compatible format. A signed download URL was issued, but downloading/inspecting the exported file outside Cloudflare was not verified. Treat the export as generated, not as an independently archived/restored backup.

Staging rehearsal:
- Created disposable D1 `minh-se-gap-nhau-db-staging`, ID `c4b8db1b-dc31-4d99-98e7-2357516d6509`, APAC.
- Applied source migrations 0001–0007 in order.
- Seeded fixture users, profiles, a couple, two active members, session, cleanup job, reunion/relationship records and a Moment before applying 0003–0007.
- All migrations completed successfully.
- Verified existing fixture rows remained present; `PRAGMA foreign_key_check` returned no violations.
- Verified cleanup job leases/retry scheduling, media object-key idempotency, profile media cleanup insertion, and the reactivation trigger rejecting a third active member.
- The repository's `schema-acceptance.sql` could not run verbatim through the Cloudflare SQL API because that API rejects TEMP table creation; equivalent checks were executed as separate read-only/write queries. This is a tooling limitation, not a failed migration.

Production migration:
- Created Wrangler-compatible `d1_migrations` bookkeeping table using the documented schema.
- Recorded 0001 and 0002 as baseline only after verifying their full schema artifacts already existed.
- Applied exact source SQL for 0003–0007 sequentially and recorded each migration name.
- Read-back confirms seven ledger entries, `cleanup_jobs.lease_until`, `users.auth_version`, `sessions.auth_version`, `media_cleanup_jobs`, `profile_media_cleanup_jobs`, and `couple_members_max_two_on_activate`.
- `PRAGMA foreign_key_check` returned no violations; user/shared table row counts remain zero.

## Production Worker deployment gate — BLOCKED

The current Worker deployment is still an older version; it was not redeployed. Cloudflare read-back of Worker settings/secrets shows:
- Present: `JWT_SECRET`, `APPLE_CLIENT_ID`, `APP_ORIGIN`, `GOOGLE_REDIRECT_URI`, D1, R2 and Durable Object bindings.
- Missing: `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, email sending binding `EMAIL`, `EMAIL_FROM`, and production `AUTH_IP_LIMITER` / `AUTH_IDENTITY_LIMITER` bindings.
- Worker source explicitly fails closed for Google OAuth without its client ID/secret and for email registration/password reset without email binding/from address.
- The latest source cannot be safely deployed as a fully working production configuration until the owner configures these provider and binding dependencies. Do not send secret values in chat or commit them to Git.

Production migration is complete. Production Worker deployment is not complete. PR #2 remains Draft/unmerged; `main` remains untouched.
 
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

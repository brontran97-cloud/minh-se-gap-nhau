# 100x Evidence Log — Mình Sẽ Gặp Nhau

Last updated: 2027-01-01
Active branch: `feature/cloudflare-backend`
PR: #2 — Draft, open, unmerged.

## Latest complete application-source CI — Run #469

- Run ID: `53112055820`
- Validated application-source commit: `becd51447c9f1ad219242746f6fa273b270ba15d`
- Overall workflow: Cloudflare verification and iOS build/test jobs **SUCCESS**.
- Dependency audit: **0 vulnerabilities** (zero High/Critical).
- Worker type-check: **PASSED**.
- Node unit tests: **16 passed**.
- Workerd integration: **8 files, 25 tests passed**:
  - data integrity (5)
  - unlink isolation (1)
  - Moment media lifecycle/privacy (7)
  - invitation redemption (2)
  - auth-version invalidation (1)
  - upload/unlink race (1)
  - Moment cleanup retry/expired lease (2)
  - profile avatar lifecycle and cleanup (6)
- Worker bundle build and Wrangler deployment dry-run: **PASSED**.
- XcodeGen, WidgetKit metadata, iOS Simulator build: **PASSED**.
- XCTest: **40 tests, 0 failures; TEST SUCCEEDED**.

## Current PR-head CI #472 — Run 472

- Run ID: `53112571871`
- Validated workflow-only commit: `9e28252a1ce0b433501b29ef2a0eff632682954a`
- Cloudflare verification: **SUCCESS**, 8 Workerd files / 25 tests, zero dependency vulnerabilities.
- iOS build and XCTest: **SUCCESS**, 40 tests / 0 failures; TEST SUCCEEDED.
- Only change after the application-source snapshot was the GitHub Actions concurrency key; no app/backend/migration/test source changed.

### Verification boundaries

Workerd tests use simulated D1/R2/Durable Object bindings and controlled failure fixtures. They are not hosted Cloudflare failure-injection or two-device acceptance tests. Production migrations 0003–0007 remain unapplied; the current Worker is undeployed.
## Previous complete CI baseline — Run #434

- Run ID: `53095175758`
- Validated commit: `c29b320680c7d0108e0af249a93b7a68284b127e`
- Overall workflow: both jobs **SUCCESS**.
- Cloudflare verification: zero High/Critical advisories; Worker type-check, Node unit tests, Worker bundle and Wrangler dry-run passed.
- Workerd: **5 files, 16 tests passed**: data-integrity (5), unlink isolation (1), media lifecycle (7), invitation redemption (2), auth-version (1).
- iOS: XcodeGen, WidgetKit metadata and Simulator build passed; XCTest **40 executed, 0 failures; TEST SUCCEEDED**.
- P0 complete for this source snapshot.

Run #435 (ID `53095181526`) was started for the same code SHA; Cloudflare verification and iOS Simulator build passed, with XCTest still in progress at last read. #434 already provides a complete green run for the identical source SHA.

## Earlier source snapshot and CI (superseded by current-head CI #439)

### Run #395
- Run ID: `53094176916`
- Commit: `f977e37329240bfd0fbbc9a4a4e5fa6e99bb7f8e`
- Cloudflare verification: **PASSED**
  - npm dependency audit passed with zero High/Critical issues.
  - TypeScript Worker type-check passed.
  - Cleanup policy unit tests passed.
  - Cloudflare Workerd D1/R2/Durable Object integration tests passed.
  - Worker bundle build passed.
  - Wrangler deployment dry-run passed.
- iOS:
  - XcodeGen passed.
  - Widget metadata validation passed.
  - iOS Simulator build passed.
  - XCTest was still in progress at the last read. Final XCTest result: **NOT YET VERIFIED**.

### Other runs
- #394 / run ID `53094172344`, same source SHA: Cloudflare verification passed; iOS job in progress at last read.
- #391 / run ID `53094085849`: Cloudflare verify passed; earlier iOS job was still running.
- #350 / run ID `53092147361`: full workflow passed on an earlier source revision.
- #324 / run ID `53087123838`: Cloudflare verification and iOS/XCTest passed on the baseline snapshot.

## Workerd integration coverage in current feature branch

- R2 upload and D1 Moment metadata write.
- Moment soft-delete with durable cleanup job and R2 object deletion.
- Couple media gate blocks upload after close.
- Orphaned upload intent alarm deletes object with no D1 record.
- Recovery retains an R2 object when D1 confirms a committed Moment.
- R2 deletion failure persists a retryable cleanup job and a later retry completes deletion.
- Expired cleanup leases are reclaimed after a simulated worker interruption.
- Profile avatar cleanup has a separate owner-scoped outbox; Workerd tests cover replacement/removal, R2 failure/retry, current-avatar protection/requeue, concurrent upload and repeated deletion while cleanup is pending.
- Concurrent upload/unlink serialization leaves no couple-scoped D1 rows or R2 objects while preserving both personal accounts.
- Deleted Moment media is denied even while the R2 object remains.
- Partner avatar is readable only by owner/active couple member; outsider receives 404.
- Account auth_version denies access JWT minted before password change.
- Refresh session with stale auth_version is rejected after password change even if its revoked_at is cleared in the test to simulate a race.
- One active couple per account is enforced by D1 unique index.
- Maximum two members is enforced on INSERT and inactive-member reactivation UPDATE.
- Reunion and relationship history operations are idempotent by operation ID.

## Unit test coverage

- Cleanup lease duration and retry backoff.
- PBKDF2 new hash strength and correct-password verification.
- Legacy 120,000 hash compatibility and needs-rehash detection.
- Malformed/unsupported hash rejection.
- Fixed dummy hash validity for unknown-account login timing.
- Rate-limit key route/IP isolation and hashed identity.
- Auth-version integer matching and old-token invalidation.

## Production Cloudflare read-back — 2027-01-01

### D1 schema
Database: `minh-se-gap-nhau-db`
ID: `31deb9ef-2ca3-4a4f-81fc-b19fdda56648`

Tables returned:
`audit_events`, `cleanup_jobs`, `couple_members`, `couples`, `email_tokens`, `invitations`, `moments`, `oauth_codes`, `oauth_states`, `profiles`, `relationship_history`, `relationship_profiles`, `reunion_history`, `reunion_plans`, `sessions`, `users`.

Schema checks:
- `media_cleanup_jobs`: absent.
- `profile_media_cleanup_jobs`: absent.
- `users.auth_version`: absent.
- `sessions.auth_version`: absent.
- Trigger `couple_members_max_two` on INSERT: present.
- Trigger `couple_members_max_two_on_activate` on UPDATE: absent.
- No `d1_migrations` table was found in sqlite_master; migration state is inferred from actual schema artifacts.

Read-only row counts:
- users: 0
- couples: 0
- couple_members: 0
- moments: 0
- invitations: 0
- audit_events: 0

Conclusion: remote production currently has pre-hardening D1 schema. Migrations 0003–0007 exist in source but are NOT applied to remote D1.

### Worker
- Worker: `minh-se-gap-nhau-api`.
- workers.dev was previously enabled/read back.
- Older deployed revision returned `GET /health` HTTP 200 and unauthenticated `GET /v1/me` HTTP 401 `authentication_required`.
- Current feature-branch Worker has NOT been deployed; these smoke checks do not validate current source.

### Other resources
- R2 bucket: `minh-se-gap-nhau-media`, private.
- Durable Object class: `CoupleRealtimeRoom`, existing SQLite-backed namespace.
- Cron: `*/5 * * * *`.
- Auth rate-limit bindings exist in feature-branch Wrangler config but production binding read-back has not been performed.

## External/owner-dependent checks — NOT RUN

- Live Apple identity token and App ID capability.
- Live Google OAuth Authorization Code + PKCE with owner credentials.
- Email verification/reset via verified sender and real mailbox.
- Two physical iPhones / two independent user accounts.
- Hosted R2 delete-failure and retry injection.
- Hosted upload/unlink race and DO interruption recovery.
- Independent security penetration test.
- Production migration/deploy of migrations 0003–0006.
- TestFlight/App Store signing and release QA.

## Default branch incident

Two file-creation calls omitted the feature branch and briefly wrote `backend/cloudflare/src/password-hasher.ts` and `backend/cloudflare/src/datetime-validation.ts` to the default branch. Both were removed by subsequent delete commits and read-back confirmed absent. The add/delete commits remain in default-branch history. No PR merge or production deployment occurred. Do not rewrite history without explicit owner approval.

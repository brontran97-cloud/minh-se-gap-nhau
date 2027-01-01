# SMART Product and Engineering Review

Review date: 2027-01-01
Product: Mình Sẽ Gặp Nhau
Review scope: native iOS app, Cloudflare backend, data lifecycle, privacy, synchronization and MVP release readiness.

## Executive assessment

The project has a coherent product proposition: a private, camera-first shared space for exactly two partners. The current branch contains the primary app screens and a Cloudflare backend implementation, and the latest CI run passes. The product is not release-ready because provider setup, deployed runtime verification, two-device acceptance and several data-lifecycle/security tests remain incomplete.

The main delivery risk is not the UI. It is proving that authentication, pairing, realtime, private media and unlink remain correct under concurrency and failure.

## Feature inventory

| Area | Current source status | Runtime evidence | Assessment |
|---|---|---|---|
| Welcome and authentication UI | Implemented | Simulator build + XCTest pass | PARTIAL: provider setup is incomplete |
| Email/password registration and login | Implemented in Worker | No live email test | BLOCKED by verified sender |
| Apple Sign In | Worker and native flow implemented | No live identity-token test | PARTIAL |
| Google OAuth | Authorization Code + PKCE source implemented | No live provider test | BLOCKED by owner credentials |
| Profile name and avatar | Account-scoped UI, D1 and R2 source | No two-account isolation test | PARTIAL |
| Pairing and invitation | One-time 256-bit token, 24-hour expiry, D1 membership constraints | No concurrent hosted test | PARTIAL |
| Reunion countdown | Shared date API and local widget snapshot | No two-device runtime test | PARTIAL |
| Relationship milestones | Date-only shared value and calendar calculation | Unit tests exist; no two-device test | PARTIAL |
| Camera-first Moments | AVFoundation capture, review, private upload/feed | No live R2 test | PARTIAL |
| Moments deletion | Owner-scoped API exists | R2 failure/retry not proven | HIGH RISK |
| Shared history | D1 history triggers and read API | No hosted verification | PARTIAL |
| Realtime | Couple-specific Durable Object room | No reconnect/two-device test | PARTIAL |
| Unlink and shared-data cleanup | D1 deletion batch, R2 cleanup job and Cron retry | No injected-failure acceptance test | HIGH RISK |
| Widgets | WidgetKit target and App Group snapshot | Build passes; physical device not tested | PARTIAL |
| Notifications | Preferences/product requirements exist | Not implemented end-to-end | NOT IMPLEMENTED |
| Accessibility and camera permissions | SwiftUI semantic styles and permission handling exist | No physical-device audit | NOT ASSESSED |
| CI | Worker typecheck/build, SQLite migrations, iOS build and XCTest | Run #226 passed | VERIFIED AT SOURCE/CI LEVEL |

## Confirmed findings

### F-01 — Unlink did not notify the other active device
- Severity: High
- Evidence: the unlink transaction removed membership and couple rows without publishing an invalidation event to the couple's Durable Object room.
- Impact: a partner device with an open WebSocket could retain stale shared UI state until a later refresh.
- Fix in current branch: emit a `couple_unlinked` invalidation event after the D1 batch; clients already refresh canonical state on realtime events.
- Verification required: two-device test proving both clients clear shared state after unlink.

### F-02 — JSON request size check could be bypassed without Content-Length
- Severity: Medium
- Evidence: `bodyJson` previously called `request.json()` after checking only the optional Content-Length header.
- Impact: chunked or unknown-length JSON bodies were not bounded by the application-level 16 KiB limit.
- Fix in current branch: read the request stream with the shared bounded-body reader and reject oversized payloads.
- Verification required: test both Content-Length and chunked oversized requests.

### F-03 — JWT verification did not validate the encoded header
- Severity: Medium
- Evidence: signature verification used a fixed HMAC key but accepted any decoded JWT header.
- Impact: non-canonical token headers were accepted despite the issuer always producing HS256/JWT tokens.
- Fix in current branch: require `alg=HS256`, `typ=JWT`, UUID subject, email, valid issued-at and expiry claims.
- Verification required: positive and malformed-header/claim tests.

### F-04 — Moment deletion does not wait for R2 deletion
- Severity: High
- Evidence: `deleteMoment` soft-deletes metadata and schedules R2 deletion with `waitUntil`, then immediately reports success.
- Impact: a failed R2 delete can leave a private orphan object with no dedicated retry record.
- Recommended fix: persist per-object media cleanup jobs and process them idempotently from the existing Cron worker. Do not report media deletion complete until R2 confirms it.

### F-05 — Upload/unlink concurrency is not proven safe
- Severity: High
- Evidence: Moment upload checks active membership, writes R2, then inserts D1 metadata; unlink can delete membership and run prefix cleanup between these operations.
- Impact: an upload racing with unlink can create an object after the cleanup job has already listed the prefix.
- Recommended fix: introduce a couple-scoped serialization/lease protocol or a durable upload-intent record, and make cleanup wait until in-flight uploads are closed. Add an injected race test.

### F-06 — Authentication abuse controls are not explicit
- Severity: Medium
- Evidence: public registration, login, password-reset and OAuth-start routes have no application-level rate-limit policy in the reviewed Worker source.
- Impact: brute-force, enumeration and email-abuse exposure.
- Recommended fix: configure Cloudflare rate limiting for auth routes; use generic account-existence responses and monitor abuse. Confirm plan/limits before enabling public onboarding.

### F-07 — Public Worker URL was disabled
- Severity: High (availability)
- Evidence: Cloudflare API reported workers.dev `enabled=false`.
- Fix: workers.dev subdomain was enabled and read back as `enabled=true`.
- Verification required: independent HTTP GET to `/health` and authenticated endpoint smoke tests. The web fetch attempt could not access the endpoint, so runtime HTTP is still NOT VERIFIED.

## SMART delivery goals

### S1 — Make the public API observable and reachable
- Specific: expose the intended Worker endpoint and verify health and route behavior.
- Measurable: `GET /health` returns HTTP 200 with the expected service identifier; authenticated route returns 401 without a token; no unexpected 5xx in smoke tests.
- Achievable: workers.dev is enabled; only runtime smoke tests and route checks remain.
- Relevant: iOS cannot use the backend until the endpoint is reachable.
- Time-bound: complete before the next integration milestone.

### S2 — Close high-risk data lifecycle defects
- Specific: make Moments deletion retryable and serialize/close upload operations during unlink.
- Measurable: 100% of test media objects are deleted after normal and injected-failure retries; no post-unlink object or shared row survives; personal avatars remain.
- Achievable: extend the existing D1 cleanup-job pattern and Durable Object room.
- Relevant: user privacy and the core promise of unlink.
- Time-bound: before any TestFlight external testing.

### S3 — Prove pairing and isolation
- Specific: test invitation creation/redemption, one active couple per account and two-member cap with concurrent requests.
- Measurable: 0 unauthorized cross-couple reads/writes; exactly one successful redemption per invitation; all invalid/replayed/expired cases rejected.
- Achievable: D1 unique index and trigger already exist; add integration tests against a disposable D1 instance and hosted staging.
- Relevant: the central product invariant is exactly two partners.
- Time-bound: before enabling general account onboarding.

### S4 — Prove synchronization on real devices
- Specific: validate reunion date, relationship date, history and Moments across two physical iPhones.
- Measurable: all canonical changes appear on the partner device within 2 seconds on a stable network; reconnect reconciles state; no duplicate history or Moments after retry.
- Achievable: Worker API and Durable Object event channel exist; physical acceptance remains.
- Relevant: local-only UI is not sufficient for a shared relationship product.
- Time-bound: before TestFlight release candidate.

### S5 — Complete authentication provider setup
- Specific: configure and verify Apple, Google and email flows.
- Measurable: one successful and one negative test for each provider; refresh rotation, logout, email verification and password recovery pass; no secrets in the app binary or repository.
- Achievable: Apple configuration and Google credentials/email sender are owner-controlled dependencies.
- Relevant: each person needs an independent identity.
- Time-bound: before onboarding external testers.

### S6 — Establish release quality
- Specific: close all Critical/High findings and run a repeatable regression suite.
- Measurable: 100% CI green; all MVP acceptance criteria checked; zero open Critical/High findings; two-device acceptance signed off.
- Achievable: scope is limited to a two-person private space, not a general social network.
- Relevant: protects a privacy-sensitive product and avoids premature release.
- Time-bound: release candidate gate.

## Prioritized next actions

1. Verify public Worker HTTP health and protected-route behavior.
2. Add backend integration tests for JWT, request-size bounds, pairing races, history idempotency and cleanup retry.
3. Implement durable per-Moment R2 deletion jobs.
4. Implement upload/unlink concurrency protection and failure-injection tests.
5. Configure Cloudflare rate limits for public auth routes.
6. Run two-account/two-device tests for profile isolation, pairing, realtime, Moments, countdown and unlink.
7. Complete provider credentials, email sender, App Store signing and physical-device QA.

## SMART scorecard

| Dimension | Score | Reason |
|---|---:|---|
| Specificity | 4/5 | Core product and invariants are clear; notifications and account recovery still need final UX contracts. |
| Measurability | 3/5 | CI and schema checks are measurable; hosted/runtime and two-device metrics are not yet collected. |
| Achievability | 4/5 | MVP scope is focused; security and provider work remain material but bounded. |
| Relevance | 5/5 | Features map directly to the private two-person relationship use case. |
| Time-bound | 2/5 | Milestones are now defined as release gates, but external credentials and physical-device availability determine exact calendar dates. |

Overall: 18/25. This is a focused MVP with credible source-level progress, but its proof of runtime correctness and privacy guarantees is not yet sufficient for release.

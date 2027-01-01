# SMART Product and Engineering Review

Review date: 2027-01-01 (Cloudflare security and data integrity hardening)
Product: Mình Sẽ Gặp Nhau
Review scope: native iOS app, Cloudflare backend, data lifecycle, privacy, synchronization and MVP release readiness.

## Executive assessment

The project has a coherent product proposition: a private, camera-first shared space for exactly two partners. The current branch contains the primary app screens and a Cloudflare backend implementation. Latest complete application-source CI #469 passed Cloudflare verification and iOS Simulator build, plus all 40 XCTest cases with 0 failures; the Worker Workerd suite passed 25 tests across 8 files. Current PR-head CI #472 also completed both jobs successfully after a workflow-only concurrency change. The product is not release-ready because production migration/deployment, provider setup, hosted failure injection and two-device acceptance remain incomplete.

The main delivery risk is proving authentication, pairing, realtime, private media and unlink under concurrency and failure. Source hardening now adds couple-scoped media serialization, durable upload intents and retryable per-object cleanup; hosted failure-injection and two-device evidence remain outstanding.

## Feature inventory

| Area | Current source status | Runtime evidence | Assessment |
|---|---|---|---|
| Welcome and authentication UI | Implemented | Simulator build + XCTest pass | PARTIAL: provider setup is incomplete |
| Email/password registration and login | Implemented in Worker | No live email test | BLOCKED by verified sender |
| Apple Sign In | Worker and native flow implemented | No live identity-token test | PARTIAL |
| Google OAuth | Authorization Code + PKCE source implemented | No live provider test | BLOCKED by owner credentials |
| Profile name and avatar | Account-scoped UI, D1 and R2 source; durable per-user avatar cleanup queue with leases/backoff | Six Workerd lifecycle tests; no live two-account isolation test | PARTIAL – hosted/two-device acceptance required |
| Pairing and invitation | One-time 256-bit token, 24-hour expiry, D1 membership constraints | No concurrent hosted test | PARTIAL |
| Reunion countdown | Shared date API and local widget snapshot | No two-device runtime test | PARTIAL |
| Relationship milestones | Date-only shared value and calendar calculation | Unit tests exist; no two-device test | PARTIAL |
| Camera-first Moments | AVFoundation capture, review, private upload/feed | No live R2 test | PARTIAL |
| Moments deletion | Owner-scoped API, D1 cleanup outbox, leases/backoff and media metadata authorization | Workerd D1/R2/DO lifecycle and privacy coverage passes in #469 (25 tests across 8 files total) | PARTIAL – hosted failure injection required |
| Shared history | D1 history triggers and read API | No hosted verification | PARTIAL |
| Realtime | Couple-specific Durable Object room | No reconnect/two-device test | PARTIAL |
| Unlink and shared-data cleanup | Couple gate, serialized media operations, upload-intent recovery, R2 prefix job | Workerd unlink isolation test passed in #434; hosted race/failure injection not run | PARTIAL – concurrency acceptance required |
| Widgets | WidgetKit target and App Group snapshot | Build passes; physical device not tested | PARTIAL |
| Notifications | Preferences/product requirements exist | Not implemented end-to-end | NOT IMPLEMENTED |
| Accessibility and camera permissions | SwiftUI semantic styles and permission handling exist | No physical-device audit | NOT ASSESSED |
| CI | Worker typecheck/build, D1/R2/DO tests, Wrangler dry-run, dependency gate, iOS build/XCTest | #469 complete: 25 Workerd / 40 XCTest; #472 current workflow-only PR head also passed both jobs | VERIFIED FOR APPLICATION SOURCE |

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

### F-04 — Moment deletion R2 failure recovery
- Severity: High before fix; source remediation implemented
- Evidence: the previous handler soft-deleted metadata and scheduled R2 deletion with `waitUntil`, without a durable retry record.
- Fix in current source: D1 metadata deletion and per-object cleanup-job insertion are committed together. R2 deletion is attempted immediately; failures retain a D1 job with unique object key, processing lease, attempt count and exponential backoff. Cron and the authenticated retry endpoint process outstanding jobs.
- Remaining verification: inject R2 delete failures and prove the job completes after recovery; verify private media remains inaccessible while pending.

### F-05 — Upload/unlink concurrency
- Severity: High before fix; source remediation implemented
- Evidence: the previous Worker wrote R2 and D1 in separate operations while unlink could delete membership and sweep the prefix concurrently.
- Fix in current source: CoupleRealtimeRoom serializes Moment create/delete, alarm recovery and unlink close operations. Unlink closes the couple media gate before the D1 transaction. Uploads write a durable DO upload intent before R2; alarm recovery checks D1 before deleting or clearing the intent. If unlink's D1 transaction fails, the gate reopens only after active membership is confirmed.
- Remaining verification: run concurrent upload/unlink and process-crash failure-injection tests against a disposable Cloudflare environment.

### F-06 — Authentication abuse controls
- Severity: Medium before remediation; partially remediated
- Evidence: the earlier Worker exposed registration, login, password-reset and OAuth-start routes without application-level throttling.
- Fix in current source: per-route/IP rate limits (30/minute) and hashed-identity limits (5/minute for registration, login and password reset); fail closed if the binding errors; generic registration response and fixed-cost dummy KDF reduce enumeration.
- Remaining risk: Cloudflare counters are approximate and location-scoped, not a strict global quota. Current bindings are not deployed or live-read-back verified.
- Required verification: deployed smoke test for 429 behavior, binding read-back, WAF/bot controls and alerting before broad public onboarding.

### F-07 — Public Worker URL availability
- Severity: Resolved
- Evidence: Cloudflare API read-back confirmed workers.dev enabled. Live `GET /health` returned HTTP 200; unauthenticated `GET /v1/me` returned HTTP 401 `authentication_required`.
- Scope: these checks prove the deployed version's routing and auth gate only. They do not prove the latest un-deployed source changes.

### F-08 — Private media authorization did not check current Moment metadata
- Severity: High before remediation; source fix implemented
- Evidence: the earlier media handler checked active couple membership but did not require the requested object key to belong to a current non-deleted Moment row.
- Fix: media reads now join active D1 Moment metadata and require the exact storage key; avatar reads require the current D1 avatar key and owner/active-partner membership.
- Verification: workerd tests cover deleted Moment denial and outsider avatar denial. Hosted runtime verification remains.

### F-09 — Password storage work factor and session invalidation
- Severity: High before remediation; source fix implemented, current CI pending
- Evidence: password hashes used PBKDF2-SHA256 with 120,000 iterations; password change/reset revoked refresh sessions but did not invalidate outstanding access JWTs immediately.
- Fix: new hashes use PBKDF2-SHA256 600,000 iterations with a 16-byte random salt and 32-byte derived key; legacy hashes remain compatible and migrate on successful login. D1 `users.auth_version` invalidates old access tokens after password change/reset. `sessions.auth_version` fences refresh-token rotation so an old session cannot mint a replacement token after a concurrent credential reset.
- Verification: unit tests and Workerd tests cover hash migration, stale access-token rejection and stale refresh-token rejection. Cloudflare verification passed in #395; iOS XCTest is still pending at last poll. Production D1 does not yet have migrations 0004/0005.

### F-10 — Unused direct Google ID-token login lacked nonce binding
- Severity: Medium before remediation; source fix implemented
- Evidence: an unused direct ID-token login route validated claims without requiring a nonce.
- Fix: remove the route; native Google sign-in uses Authorization Code + PKCE, one-time state, nonce and exchange code. Token/JWKS calls have bounded timeouts.
- Verification: current Worker build and integration CI pending.

### F-11 — Couple member reactivation could bypass the two-member cap
- Severity: Medium before remediation; source fix implemented
- Evidence: the original D1 trigger limited active members on INSERT but did not guard an UPDATE that changed an inactive row back to active.
- Fix: migration 0006 adds a BEFORE UPDATE trigger that preserves the two-member cap on reactivation.
- Verification: Workerd D1 integration test attempts to reactivate a third member in a full couple; Cloudflare verification passed in #395. Production D1 does not yet contain the trigger.

### F-12 — Profile avatar cleanup was not durable

- Severity: Medium
- Evidence: avatar replacement/removal previously changed the D1 pointer and attempted direct R2 deletion; a failed R2 delete could leave an untracked old object.
- Fix in current source: migration 0007 adds an owner-scoped cleanup outbox. The old key is queued in the same D1 batch that changes the canonical `avatar_key`; cleanup uses leases and backoff, refuses to delete a key still referenced by D1, and retries through Cron/manual cleanup. A repeated DELETE reports `202` while earlier cleanup is pending.
- Verification: six Workerd tests cover replacement, deletion, R2 failure/retry, retention/requeue while referenced, concurrent uploads and repeated deletion. CI #469 passed 25 Workerd tests overall.
- Remaining verification: hosted R2 failure injection and two-account/two-device avatar isolation remain unverified; migration 0007 is not applied to production.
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

1. Complete the current iOS XCTest job in CI #395; Cloudflare verification on the same source snapshot passed.
2. Apply no production changes yet: remote schema read-back shows migrations 0003–0006 are not applied. Prepare a migration/rollback runbook and wait for owner release approval.
3. Add hosted failure injection for R2 delete/retry, concurrent invitation redemption and upload/unlink operations using disposable resources.
4. Verify production Rate Limiting bindings only after approved deployment.
5. Run two-account/two-physical-iPhone acceptance and complete Apple/Google credentials, verified email sender and TestFlight setup.

## SMART scorecard

| Dimension | Score | Reason |
|---|---:|---|
| Specificity | 4/5 | Core product and invariants are clear; notifications and account recovery still need final UX contracts. |
| Measurability | 3/5 | CI and schema checks are measurable; hosted/runtime and two-device metrics are not yet collected. |
| Achievability | 4/5 | MVP scope is focused; security and provider work remain material but bounded. |
| Relevance | 5/5 | Features map directly to the private two-person relationship use case. |
| Time-bound | 2/5 | Milestones are now defined as release gates, but external credentials and physical-device availability determine exact calendar dates. |

Overall: 18/25. This is a focused MVP with credible source-level progress, but its proof of runtime correctness and privacy guarantees is not yet sufficient for release.


## SMART feature addition — Profile location, timezone and distance

### Product contract

A user can select and update their current city/locality and country in their personal profile. After pairing, both active members can see each other's selected city, country, IANA timezone and current local time, plus an approximate straight-line distance when both locations are available.

The feature does not publish a street address or precise GPS position. MapKit search is user-initiated; coordinates are rounded to two decimal places before upload. There is no background tracking or location history. Users can remove their shared profile location at any time.

### State and business rules

- `not_set`: no profile location exists; show a clear empty state and do not infer a partner location.
- `selected_locally`: user selected a MapKit locality; do not show success until the Worker confirms persistence.
- `shared`: validated profile location is stored for the authenticated account and is visible only to the other active member of the same couple.
- `removed`: the profile location row is deleted; partner clients receive an invalidation and refetch.
- Unpaired users can read and update only their own location. Couple membership is derived server-side; clients cannot pass a couple ID to read someone else's location.
- Unlink revokes partner access but preserves each account's personal location record.
- Distance is computed only when both members have valid coarse coordinates. The UI labels it as approximate straight-line distance.
- Timezone is an IANA identifier selected from the resolved MapKit place. Local time and offset are recalculated for the current date, including daylight-saving changes.

### SMART acceptance criteria

**Specific:** add location editing to Profile and a two-member location/timezone summary to Pairing.  
**Measurable:** one location record per account; only two current members can read the pair summary; coordinates are rounded to 0.01 degrees; no email or street fields are returned; distance and timezone results pass deterministic unit tests.  
**Achievable:** use MapKit place search, the existing Cloudflare Worker/D1 authentication boundary, and the existing Durable Object invalidation channel.  
**Relevant:** helps long-distance partners understand where the other person is, the time at their location, and the approximate separation without live tracking.  
**Time-bound:** complete source implementation and automated tests before the next iOS preview milestone; require two-device acceptance before release.

### Required verification

- Valid city/country selection saves and reappears after app restart.
- Reject malformed country codes, out-of-range coordinates, coordinates more precise than two decimals, and invalid IANA timezone identifiers.
- A paired partner can see both coarse locations; an outsider and an unpaired account cannot.
- Clearing a location removes it from the partner view after realtime invalidation/refetch.
- Unlink immediately removes partner visibility while preserving the owner's personal location row.
- Haversine distance handles same-point, short and long distances; timezone comparison handles equal zones, different zones with equal current offsets, and daylight-saving date changes.

# ADR-0001: Couple-scoped media lifecycle on Cloudflare

Status: Implemented in feature-branch source; Cloudflare CI verification passed; production rollout pending
Date: 2027-01-01

## Context

Moments media has two persistence systems: D1 stores ownership and metadata, while R2 stores binary image objects. These stores do not participate in one atomic transaction. A direct upload/delete followed by metadata mutation can leave orphaned objects or broken metadata when one side fails. Upload racing with unlink can also create a new object after a prefix cleanup has completed.

## Decision

### 1. Couple-scoped serialization

Route Moment creation, Moment deletion and the start of unlink through the Durable Object named by the couple ID. A promise lane serializes these operations across asynchronous R2 and D1 calls. The unlink path closes the couple's media gate before deleting membership and shared metadata. If the D1 unlink transaction fails, the Worker reopens the gate only after confirming active membership still exists.

### 2. Upload write-ahead intent

Before writing an image to R2, persist an upload intent in the couple Durable Object's durable storage and schedule an alarm. Then write R2 and insert D1 metadata. Clear the intent only after both stores have committed.

The alarm recovery routine is serialized through the same operation lane:
- If the D1 moment row exists, retain the R2 object and clear the stale intent.
- If no D1 row exists, delete the R2 object and clear the intent.
- If D1 or R2 is unavailable, retain the intent and retry on a later alarm.

This closes the crash window between R2 put and D1 insert.

### 3. Durable per-object deletion jobs

Moment deletion atomically soft-deletes the metadata row and inserts a D1 cleanup job. R2 deletion is attempted immediately. A failure leaves a retryable job with:
- unique object key (idempotency),
- processing lease (crash recovery),
- attempt counter,
- next-attempt timestamp,
- bounded exponential backoff (one-hour cap),
- last error and completion timestamp.

The five-minute Worker Cron processes pending jobs. The authenticated manual retry endpoint can also process jobs owned by the requesting account. An unlink prefix cleanup marks any per-object jobs for that couple complete after R2 prefix deletion succeeds.

### 4. Unlink invariant

Once the Durable Object closes the couple gate, no new Moment write or delete operation can pass. Existing media operations finish before close is processed. The Worker then deletes shared D1 state and runs the R2 prefix cleanup. Personal account rows and personal avatar keys are outside the couple prefix and are not deleted.

### 5. Personal profile avatar lifecycle

Profile avatar uploads use a per-user key under `profiles/{userId}/`. Replacing or removing an avatar performs a compare-and-swap update against the profile's previous avatar_key and inserts a `profile_media_cleanup_jobs` row in the same D1 batch. The cleanup worker claims a lease, atomically checks whether the key is still the profile's canonical avatar, and only then deletes the R2 object. R2 failures return the job to pending with bounded backoff; the five-minute Cron and authenticated retry route process outstanding jobs. Repeated DELETE requests report 202 while a prior cleanup remains pending instead of claiming completion. This queue is separate from the couple Moments prefix and is never swept by unlink.

## Invariants

1. A committed D1 Moment row must refer to an R2 object that has been written successfully.
2. An uncommitted R2 upload must have either a durable upload intent or a persisted media cleanup job until deletion succeeds.
3. A deleted Moment must not reappear in feed queries; its R2 object deletion remains retryable until confirmed by the R2 API.
4. Unlink closes the couple media gate before deleting couple membership.
5. A completed unlink cleanup job means the entire couple Moments prefix was successfully deleted.
6. A cleanup lease can be reclaimed after expiry; retries are idempotent by object key.
7. Couple unlink cleanup never deletes personal profile avatar objects.
8. Profile avatar cleanup deletes an object only when the current D1 profile no longer references that exact key.

## Failure handling

| Failure point | Recovery |
|---|---|
| R2 put fails after intent is persisted | DO alarm checks D1 and deletes any partial object, then clears intent |
| D1 insert fails after R2 put | Immediate R2 compensation; if it fails, persist D1 cleanup job and retain DO intent |
| Worker/DO process stops after R2 put | Durable DO alarm recovers using upload intent |
| R2 delete fails for a single Moment | D1 cleanup job retries with lease and backoff |
| D1 unlink batch fails after close gate | Worker asks DO to reopen after verifying active membership |
| Worker stops after close gate but before D1 batch | Stale gate recovery checks membership after five minutes |
| R2 prefix delete fails during unlink | Couple cleanup job returns to pending and Cron retries |

## Verification

- D1 migrations 0003 and 0007 add separate durable cleanup queues for Moment media and personal profile avatars; migrations 0004–0006 add account/session version fencing and the membership reactivation guard.
- CI #469 (run ID `53112055820`, commit `becd514`) passed both jobs: dependency audit zero vulnerabilities, Worker type-check, 16 Node unit tests, 8 Workerd files / 25 tests, Worker build and Wrangler dry-run; iOS Simulator build and 40 XCTest / 0 failures.
- CI #472 (run ID `53112571871`) passed both Cloudflare verification and iOS build/test on workflow-only commit `9e28252`.
- Workerd coverage includes R2 retry/reclaim, upload/unlink serialization, private media authorization, avatar replacement/removal, avatar R2 failure/retry, active-avatar protection, concurrent avatar uploads and repeated delete while cleanup is pending.
- Production D1 read-back shows `media_cleanup_jobs`, `profile_media_cleanup_jobs`, `users.auth_version`, `sessions.auth_version` and the member-reactivation trigger are absent. Migrations 0003–0007 are source-only and NOT deployed.
- Live hosted R2 failure injection, Worker/DO interruption recovery, provider tests and two-physical-device acceptance remain required before release.
- Production Worker has not been updated to the current feature-branch source.

## Architecture references used as patterns

- Cloudflare D1 + R2 starter (MIT): https://github.com/j-256/d1-r2-starter-wrangler
  - Adapted patterns: feature/service boundary, D1 repository vs object-store separation, compensating actions, failure-oriented tests and immutable migration history.
  - No source files were copied.
- Cloudflare Workers best practices: https://developers.cloudflare.com/workers/best-practices/
- Cloudflare Durable Objects rules: https://developers.cloudflare.com/durable-objects/best-practices/rules-of-durable-objects/
- Cloudflare Durable Objects architecture examples: https://developers.cloudflare.com/durable-objects/best-practices/architecture-examples/

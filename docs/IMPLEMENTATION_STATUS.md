# Implementation Status

Last reviewed: 2027-01-01

## Product surface

- Native SwiftUI app targeting iOS 17+.
- Authentication entry points: Apple, Google OAuth and email/password.
- Account-specific display name and avatar.
- One active couple per account; a couple is limited to two members.
- One-time invite token with a 24-hour expiry and SHA-256 hash at rest.
- Shared reunion date and live foreground countdown.
- Shared relationship start date and calendar-based milestone calculations.
- Camera-first Moments capture, review, optional caption/place label and private feed.
- Shared history for reunion and relationship date changes.
- Home-screen / Lock Screen countdown widget backed by confirmed shared state.
- Explicit unlink confirmation and retryable shared-media cleanup design.
- Local-only mode when Cloudflare configuration is absent.

## Current backend

- Cloudflare Workers API, D1, private R2 and Durable Objects WebSockets.
- D1 contains 16 application tables, including accounts, sessions, profiles, couple membership, invitations, Moments, shared dates/history and cleanup jobs.
- D1 migrations 0001 and 0002 are applied to the project database.
- Worker `minh-se-gap-nhau-api` is deployed with D1/R2/Durable Object bindings and a five-minute cleanup Cron Trigger.
- workers.dev endpoint is enabled; the `/health` HTTP response has not yet been independently confirmed.
- Supabase SDK, configuration and backend source are removed from the Cloudflare migration branch.

## Verified

- Latest PR CI run #226 (run ID 53060972279) completed successfully.
- Cloudflare Worker TypeScript type-check passed.
- Cloudflare Worker bundle build passed.
- D1 migrations 0001–0002 passed clean SQLite application in CI.
- XcodeGen generation passed.
- Widget extension metadata validation passed.
- iOS Simulator build passed.
- All XCTest cases in the current suite passed.

## Not yet verified / release blockers

- Live HTTP response from the public Worker endpoint.
- Apple Sign In with a real Apple identity token and production App ID capability.
- Google OAuth callback/exchange with owner-supplied credentials.
- Email verification and password recovery with a verified sender and real mailbox.
- Two accounts paired across two physical iPhones.
- Realtime reconnect and canonical-state reconciliation under network interruption.
- R2 private-media access denial for non-members.
- Concurrent upload/unlink behavior and complete R2 deletion after failures.
- Push notifications and per-account reminder preferences are not implemented in the current MVP backend.
- TestFlight signing, App Store metadata and physical-device accessibility/camera review.

## Known source findings

- Request JSON parsing previously relied only on Content-Length; the Cloudflare branch now enforces the 16 KiB limit while streaming the body.
- Unlink previously did not invalidate active partner-device realtime listeners; the branch now emits a couple-unlinked event after D1 membership deletion.
- JWT verification now validates the HS256/JWT header and required subject/email/time claims.
- Moment deletion still needs a durable retry path if R2 deletion fails.
- Concurrent Moment upload and unlink still needs a serialization/cleanup acceptance test.
- Auth endpoints still need explicit abuse/rate-limit controls before public onboarding.
- Refresh-token rotation and OAuth edge cases need dedicated backend integration tests.

## Release rule

Do not mark the product production-ready until all Critical/High findings are closed, provider setup is complete, two physical devices pass the acceptance suite, and unlink proves that shared D1 rows and R2 objects are deleted while personal accounts and avatars remain.

# 100x Project State

- Project: Mình Sẽ Gặp Nhau
- Project ID: MSGN-IOS
- Run ID: MSGN-20261231-06
- Status: PARTIAL
- Repository: https://github.com/brontran97-cloud/minh-se-gap-nhau
- Branch: feature/relationship-moments
- Pull request: https://github.com/brontran97-cloud/minh-se-gap-nhau/pull/1
- Main branch: unchanged
- Last source update: 2026-12-31

## Product goal
A native iOS app for two partners with reunion countdown, relationship milestones, private camera-first moments, independent user profiles, secure authentication, two-person pairing and cross-device synchronization.

## Non-negotiable constraints
- Keep source code, identifiers, filenames, comments and technical documentation in English.
- Keep user-facing app copy in Vietnamese.
- Preserve the camera-first Moments flow.
- Keep local-only mode usable without Supabase configuration.
- Never commit provider secrets, publishable keys or service-role keys.
- Do not merge the PR or modify main.
- Do not claim remote behavior until a live Supabase project and two-account/device tests pass.

## Implemented source in this update
- [x] Romantic long-distance welcome screen with native Apple, Google and email entry points.
- [x] Email/password sign-in, account registration, password reset request, password-recovery completion screen and password validation.
- [x] Native Sign in with Apple using an ID token and SHA-256 nonce.
- [x] Google OAuth via Supabase Swift SDK and app callback URL.
- [x] App URL router for pending one-time pairing links; pending link survives sign-in.
- [x] 256-bit invitation token, URL-safe validation and SHA-256 hash-at-rest contract.
- [x] Shareable app deep link with 24-hour expiry and single-use redemption.
- [x] Explicit unlink UI with atomic database cleanup queue, membership deactivation, invitation invalidation, and deletion of shared Moments/reunion/relationship rows.
- [x] Retryable `@supabase/server` Edge Function accepts authenticated user calls scoped to their own cleanup jobs or trusted secret-key scheduled calls; removes all couple-scoped private Moments objects, including unpublished uploads; UI reports full deletion only after worker success and exposes retry.
- [x] Active membership uniqueness and two-member enforcement migration.
- [x] Per-account local profile name key and avatar folder; remote profile remains keyed by auth user ID.
- [x] Apple Sign In entitlement and custom URL scheme in XcodeGen configuration.
- [x] Unit tests added for password boundaries and invitation deep-link token validation.
- [x] Camera-first Moments source remains unchanged.

## Verification
- [x] Previous CI run #116 passed XcodeGen, WidgetKit metadata validation, iOS Simulator build and XCTest for its then-current source head. A new CI run is required for the latest backend/cleanup changes.
- [ ] Apple Sign In requires Apple Developer capability and Supabase Apple provider configuration.
- [ ] Google OAuth requires Supabase provider configuration and redirect allow-list entry.
- [ ] Email confirmation and password reset require a configured Supabase Auth project and callback allow-list.
- [ ] Migrations 001–006 are source-only; the new CI job is being added to run Deno type-check and apply all migrations to a disposable local Supabase stack. Hosted Storage cleanup, retry and concurrent two-account tests remain unrun.
- [ ] Custom scheme opens the app only when installed; universal HTTPS links are not configured.
- [ ] Two real accounts and two physical devices have not been tested.

## Backend status
- Supabase `list_projects` currently returns no projects for the connected account. No project URL or publishable key is configured.
- All six migrations remain source-only and unapplied to a hosted project. Their canonical location is `backend/supabase/migrations/`.
- Do not deploy backend or claim production authentication/pairing until the owner provisions and approves Supabase.

## Next actions
1. Verify the new CI backend job (Deno check and local Supabase migration reset) and iOS build/XCTest against the latest head.
2. Provision/select an owner-approved Supabase project, then apply migrations 001–006 and deploy `process-couple-cleanup`.
3. Configure a Vault-backed scheduled caller for orphaned cleanup jobs.
4. Run hosted two-account tests for pairing, unlink, Storage partial failure/retry and upload/unlink concurrency.
5. Validate Apple/Google providers and profile isolation on physical devices.

## Current behavior truth
- UI and client-side auth/pairing source have been committed to the feature branch.
- Auth providers and pairing cannot complete until Supabase and Apple/Google provider configuration exists.
- Invite links use a custom URL scheme and require the app to be installed.
- Profiles are scoped by authenticated user ID on the remote database and by user ID in local cache.
- Moments capture/review/feed remain local-only; partner delivery is not implemented.
- No live backend mutation, Build, Publish or PR merge has been performed.
- Unlink cleanup source is committed under `backend/supabase/`; user-owned jobs are persisted and reconciled, completed tombstones support lost-response retries, and the worker skips already-removed Storage objects.
- Upload/unlink race is serialized with a couple-row lock shared by the Storage insert policy, final object-write trigger and unlink transaction.
- A local Supabase CI job now validates migrations and the Deno Edge Function; hosted deployment remains blocked because the connected account has no Supabase projects.

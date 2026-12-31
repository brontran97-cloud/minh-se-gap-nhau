# 100x Project State

- Project: Mình Sẽ Gặp Nhau
- Project ID: MSGN-IOS
- Run ID: MSGN-20261231-04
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
- [x] Retryable service-role Edge Function removes all couple-scoped private Moments objects, including unpublished uploads; UI reports full deletion only after worker success and exposes a retry action.
- [x] Active membership uniqueness and two-member enforcement migration.
- [x] Per-account local profile name key and avatar folder; remote profile remains keyed by auth user ID.
- [x] Apple Sign In entitlement and custom URL scheme in XcodeGen configuration.
- [x] Unit tests added for password boundaries and invitation deep-link token validation.
- [x] Camera-first Moments source remains unchanged.

## Verification
- [ ] GitHub Actions XcodeGen/build/XCTest run for the latest PR head must complete; the GitHub connector currently reports no workflow run for the latest connector-created commits.
- [ ] Apple Sign In requires Apple Developer capability and Supabase Apple provider configuration.
- [ ] Google OAuth requires Supabase provider configuration and redirect allow-list entry.
- [ ] Email confirmation and password reset require a configured Supabase Auth project and callback allow-list.
- [ ] Migrations 001–006 are source-only; SQL execution, Storage cleanup, worker retries and concurrent two-account tests have not been run against a live database.
- [ ] Custom scheme opens the app only when installed; universal HTTPS links are not configured.
- [ ] Two real accounts and two physical devices have not been tested.

## Backend status
- User previously declined creating a Supabase project. No Supabase URL or publishable key is configured.
- All database migrations remain source-only and unapplied.
- Do not deploy backend or claim production authentication/pairing until the owner provisions and approves Supabase.

## Next actions
1. Wait for the latest GitHub Actions run and fix all compile/test failures.
2. Run CI for the latest head and review SQL migration lock ordering, cleanup worker authorization, active-member uniqueness and RLS.
3. Provision/configure Supabase only with explicit owner approval; configure Apple and Google providers and redirect allow-list.
4. Apply reviewed migrations and run two-account tests for invite, duplicate/reused/expired invite, third-member rejection, unlink and re-pair.
5. Validate native Apple sign-in on a provisioned iOS device and test profile isolation after account switching.

## Current behavior truth
- UI and client-side auth/pairing source have been committed to the feature branch.
- Auth providers and pairing cannot complete until Supabase and Apple/Google provider configuration exists.
- Invite links use a custom URL scheme and require the app to be installed.
- Profiles are scoped by authenticated user ID on the remote database and by user ID in local cache.
- Moments capture/review/feed remain local-only; partner delivery is not implemented.
- No live backend mutation, Build, Publish or PR merge has been performed.
- Unlink cleanup source is committed, but it is not live until migrations 001–006 and the Edge Function are deployed to an owner-approved Supabase project.

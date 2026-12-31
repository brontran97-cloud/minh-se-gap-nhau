# 100x Project State

- Project: Mình Sẽ Gặp Nhau
- Project ID: MSGN-IOS
- Run ID: MSGN-20261231-03
- Status: PARTIAL
- Repository: https://github.com/brontran97-cloud/minh-se-gap-nhau
- Branch: feature/relationship-moments
- Pull request: https://github.com/brontran97-cloud/minh-se-gap-nhau/pull/1
- Main branch: unchanged
- Last source update: 2026-12-31

## Product goal
A native iOS app for two partners with reunion countdown, relationship milestones, private camera-first moments, editable personal profiles, authentication, pairing, and secure cross-device synchronization.

## Non-negotiable constraints
- Keep source code, identifiers, filenames, comments, and technical documentation in English.
- Keep user-facing app copy in Vietnamese.
- Preserve the camera-first Moments flow.
- Keep the app usable in local-only mode without Supabase configuration.
- Never commit service-role keys or other secrets.
- Do not merge the PR or modify main.
- Do not claim backend synchronization until a live Supabase project and two-device tests pass.

## Implemented source
- [x] SwiftUI camera-first Moments with AVFoundation, PhotosUI fallback, photo review, optional caption and opt-in one-shot place label.
- [x] Local editable display name and avatar with draft/cancel behavior.
- [x] Local avatar persistence and image resizing.
- [x] Relationship duration and anniversary calculation with month-end, leap-year and timezone tests.
- [x] Supabase Swift SDK pinned to 2.56.0.
- [x] Supabase configuration parser validates HTTPS remote URLs, local development URLs, empty and unresolved settings.
- [x] One app-level Supabase backend owns client and authentication state.
- [x] Email OTP input validation requires a valid normalized email and six ASCII digits.
- [x] Remote profile repository supports profile upsert, immutable avatar upload keys, signed avatar URLs and cleanup after profile update.
- [x] Local profile, Supabase configuration and authentication validator unit tests added.
- [x] Duplicate Supabase client and authentication service implementations removed.
- [x] Profile migration and private avatar bucket policies added as source.
- [x] Relationship/moments migration grants explicit authenticated read access under RLS.
- [x] Moment publish RPC verifies the private media object exists before publishing metadata.
- [x] WidgetKit extension metadata and bundle version configuration present.
- [x] Core Location delegate uses @preconcurrency conformance.
- [x] README repository layout matches the current native source tree.
- [x] CI runs on pull request updates and manual dispatch with concurrency cancellation.

## Verification status
- [ ] Latest PR workflow run for head 0b12c4e284b71a1bfaa1132773648a34f64cced6 is queued; no full Xcode build or XCTest pass is claimed.
- [ ] GitHub Actions has repeatedly cancelled superseded PR runs; latest queued run must complete before accepting this source update.
- [ ] Supabase SDK integration compile is pending CI.
- [ ] Remote profile repository exists but is not yet wired into the profile editor.
- [ ] Pairing UI and invitation repository are not implemented.
- [ ] Moments are still local-only and are not delivered to the partner.
- [ ] Physical iPhone camera, flash, permissions and layout have not been tested.

## Backend status
- User explicitly declined Supabase project creation for now.
- No Supabase project, URL or publishable key is configured.
- Migrations are source-only and have not been applied.
- Auth, pairing, profile sync, Realtime and media upload cannot be end-to-end tested.

## Next implementation order
1. Complete the latest iOS CI build and XCTest run; fix compile/test errors before new features.
2. Add and test invitation token generation/hashing and pairing repository source without applying migrations.
3. Wire local profile UI to the optional remote profile repository with safe local-only fallback.
4. Add relationship state repository and camera-first moment upload repository after reviewing the matching SQL RPC contracts.
5. Run backend integration and two-device tests only after the owner provisions Supabase.

## Current behavior truth
- Local profile changes persist on this iPhone.
- Moments capture/review/feed remain local-only.
- Supabase auth code is present but cannot be used until project configuration is supplied.
- No migration has been applied to a live database.

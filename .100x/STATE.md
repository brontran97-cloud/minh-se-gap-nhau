# 100x Project State

- Project: Mình Sẽ Gặp Nhau
- Project ID: MSGN-IOS
- Run ID: MSGN-20261231-02
- Status: PARTIAL
- Repository: https://github.com/brontran97-cloud/minh-se-gap-nhau
- Branch: feature/relationship-moments
- Pull request: https://github.com/brontran97-cloud/minh-se-gap-nhau/pull/1
- Main branch: unchanged
- Last verified: 2026-12-31

## Goal
Deliver a stable native iOS app for two partners with relationship milestones, private camera-first moments, editable personal profiles, authentication, pairing, and secure cross-device synchronization.

## Constraints
- Source identifiers, filenames, comments, and code documentation are English.
- User-facing product copy remains Vietnamese.
- Preserve the camera-first Moments experience.
- Keep the app buildable without local Supabase credentials.
- Never commit service-role keys or other secrets.
- Do not merge the pull request or modify main.

## Implemented source
- [x] SwiftUI camera-first Moments using AVFoundation, with Photos fallback, review, caption, and optional one-shot place label.
- [x] Local display name and avatar editing with cancel-safe draft behavior.
- [x] Local avatar storage with image resizing and atomic file write.
- [x] Profile name validation tests.
- [x] Supabase Swift SDK dependency declared in XcodeGen.
- [x] Local xcconfig template and ignored local secret file path.
- [x] Optional Supabase client configuration that returns nil when settings are absent or unresolved.
- [x] Email OTP authentication service source.
- [x] Remote profile repository source with immutable avatar object keys and cleanup after profile upsert.
- [x] Profile table and private avatar bucket RLS migration source.
- [x] Core Location delegate annotated with @preconcurrency.
- [x] WidgetKit Info.plist structure and bundle version metadata configured.
- [x] CI workflow now runs on PR updates and manual dispatch, avoiding duplicate push/PR runs.
- [x] Project task state refreshed.

## Current verification
- [ ] Latest workflow run #67 is queued; no full build/test pass is claimed for the current source.
- [ ] Core Location @preconcurrency change is not yet confirmed by a completed CI log.
- [ ] Supabase SDK integration source is read back and matched against v2.56.0 API signatures; Xcode compile is pending.
- [ ] Profile remote repository is not wired into the profile UI yet.
- [ ] Authentication and pairing UI are not wired into the app root yet.

## Backend blockers
- Connected Supabase account has one organization and zero projects.
- No live project URL or publishable key exists.
- Database migrations have not been applied.
- Owner must select the organization and approve any quoted project cost before project creation.
- Auth, pairing, profile sync, moments upload, and Realtime delivery cannot be end-to-end verified without a project.

## Behavior truth
- Profile edits currently save locally only.
- Moments capture and review are local; partner delivery is not implemented.
- Reunion date is a local draft; it is not synchronized.
- Migrations remain source-only.

## Next action
Wait for the latest PR workflow result, then provision the Supabase project after owner organization and cost approval.

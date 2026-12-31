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
Deliver a stable native iOS application for two partners with relationship milestones, private camera-first moments, editable personal profiles, account authentication, pairing, and secure cross-device synchronization.

## Constraints
- Keep all source identifiers, filenames, comments, and code documentation in English.
- Keep user-facing product copy in Vietnamese.
- Preserve the existing camera-first Moments experience.
- Keep the app buildable without local Supabase credentials.
- Never commit service-role keys or other secrets.
- Do not merge the pull request or modify main.

## Completed source work
- [x] Camera-first AVFoundation Moments UI and local photo review.
- [x] Editable local display name and avatar.
- [x] Local profile storage and display-name validation tests.
- [x] Supabase Swift package declared in XcodeGen project.
- [x] Local Supabase xcconfig is gitignored; shared config has empty safe defaults.
- [x] Profile and private avatar Storage migration source added.
- [x] WidgetKit extension metadata and bundle version configuration fixed in source.
- [x] Core Location delegate conformance annotated with @preconcurrency.
- [x] CI changed to one pull-request validation lane with manual dispatch; duplicate push/PR runs removed.

## Live blockers
- [ ] Supabase organization exists but project list is empty. No backend target is available yet.
- [ ] Supabase project creation requires the owner to choose/confirm the organization and accept any quoted cost.
- [ ] Supabase migrations have not been applied to a database.
- [ ] Auth, pairing, profile sync, moments upload, and Realtime delivery are not yet connected to a live backend.
- [ ] Latest iOS workflow result for the current head has not completed.
- [ ] Physical-device camera, permission, flash, and two-device sync tests have not been performed.

## Important behavior truth
- Local profile editing currently persists only on the current device.
- Moment capture/review is camera-first, but send remains local-only.
- Reunion date remains a local draft and is not yet synchronized.
- The new profile migration is source-only until a Supabase project is provisioned and schema checks pass.

## Next action
Wait for the current PR CI run to complete, then create or configure the Supabase project after owner organization/cost confirmation.

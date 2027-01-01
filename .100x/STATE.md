# 100x Project State

- Project: Mình Sẽ Gặp Nhau
- Project ID: MSGN-IOS
- Run ID: MSGN-20270101-01
- Status: PARTIAL / VERIFYING
- Repository: https://github.com/brontran97-cloud/minh-se-gap-nhau
- Active branch: feature/cloudflare-backend
- Base branch: feature/relationship-moments
- PR #1 remains Draft and unmerged; main is unchanged.
- Last source update: 2027-01-01

## Product goal

A native iOS app for two partners with reunion countdown, relationship milestones, private camera-first moments, independent user profiles, secure authentication, two-person pairing and cross-device synchronization.

## Non-negotiable constraints

- Keep source code, identifiers, filenames, comments and technical documentation in English.
- Keep user-facing app copy in Vietnamese.
- Preserve the camera-first Moments flow.
- Keep local-only mode usable when backend configuration is absent.
- Never commit provider secrets or JWT signing secrets.
- Do not merge a PR or modify main.
- Do not claim live sync, authentication or cleanup until runtime and two-device acceptance tests pass.

## Implemented in the Cloudflare migration branch

- [x] Created Cloudflare D1 database minh-se-gap-nhau-db with APAC location hint.
- [x] Created private R2 bucket minh-se-gap-nhau-media with APAC location hint.
- [x] Applied D1 migrations 0001 and 0002.
- [x] Added D1 constraints for one active couple per user and at most two active members per couple.
- [x] Added D1 tables for users, sessions, profiles, invitations, shared dates, histories, Moments, cleanup jobs and Google OAuth PKCE state.
- [x] Added Workers API for email/password auth, Apple ID token validation, Google OAuth Authorization Code + PKCE, session rotation, profile, pairing, shared dates, history, Moments and private media.
- [x] Added Durable Object WebSocket room per couple.
- [x] Added scheduled retry of R2 cleanup jobs and expired-auth artifact pruning.
- [x] Deployed Worker minh-se-gap-nhau-api and generated JWT_SECRET as a Cloudflare Worker secret.
- [x] Configured five-minute cleanup Cron Trigger.
- [x] Replaced iOS Supabase client/repositories with Cloudflare URLSession API client, Keychain refresh-token storage and Cloudflare repositories.
- [x] Removed Supabase Swift package, configuration, old backend migrations and Supabase Edge Function.
- [x] Added CI type-check/build artifact for the Cloudflare Worker and SQLite validation for D1 migrations.
- [x] Updated architecture and unlink documentation.

## Verification status

- [x] Cloudflare Worker TypeScript type-check passed in the latest completed Cloudflare CI job before the most recent Swift initializer fix.
- [x] Cloudflare Worker bundle build passed and artifact was produced.
- [x] D1 migrations 0001 and 0002 were applied through the Cloudflare D1 API.
- [ ] Latest iOS Simulator build and XCTest must be rerun after NSObject presentation-context fix.
- [ ] Latest Worker source changes after the last artifact need a fresh type-check/build artifact before redeploy.
- [ ] Public Worker /health runtime response has not yet been independently verified.
- [ ] Apple Sign In requires the correct Apple App ID capability and a live token test.
- [ ] Google OAuth requires Google Cloud OAuth Client ID and Client Secret.
- [ ] Email/password registration and password recovery require a configured outbound email sender and verified sending domain. Cloudflare Email Service cannot send to arbitrary users on Workers Free.
- [ ] Two real accounts and two physical devices have not been tested.
- [ ] Unlink/R2 deletion failure and retry acceptance tests have not been run.

## Current Cloudflare resources

- D1 database: minh-se-gap-nhau-db (APAC)
- R2 bucket: minh-se-gap-nhau-media (APAC)
- Worker: minh-se-gap-nhau-api
- Worker URL configured in iOS xcconfig: https://minh-se-gap-nhau-api.brontran97.workers.dev
- Durable Object class: CoupleRealtimeRoom
- Cron: */5 * * * *

## Blockers / owner input needed

1. Google OAuth Client ID and Client Secret from the owner's Google Cloud project.
2. A verified sending domain and email-sending setup, or approval to use a separate transactional email provider.
3. Apple Developer App ID capability verification for bundle ID vn.brontran.minhsegapnhau.

## Next actions

1. Run the stacked PR CI against the current Cloudflare branch; fix iOS and Worker findings.
2. Verify the deployed Worker health endpoint and API bindings.
3. Configure Google OAuth credentials and email delivery after owner supplies credentials/domain.
4. Run auth, pairing, two-device realtime, Moments media and unlink/R2 cleanup acceptance tests.
5. Remove any remaining stale Supabase references and only then close the migration PR.

## Current behavior truth

- Cloudflare resources and Worker deployment exist, but public runtime health and end-to-end application behavior are not yet confirmed.
- Email/password account creation is intentionally fail-closed until email delivery is configured.
- Google OAuth code is implemented but cannot complete without owner-supplied Google credentials.
- Apple ID token validation is implemented; live provider verification remains outstanding.
- The iOS app has been switched to Cloudflare client/repository source, but its latest build has not yet passed after the final refactor.
- No production-ready claim is made.

# Cloudflare backend

This directory contains the Cloudflare replacement for the former Supabase backend.

## Resources

- Worker: `minh-se-gap-nhau-api`
- D1: `minh-se-gap-nhau-db` (APAC primary location hint)
- R2: `minh-se-gap-nhau-media` (APAC location hint, Standard storage)
- Durable Object: one `CoupleRealtimeRoom` instance per couple

## Local setup

1. Install dependencies with `npm install`.
2. Apply `migrations/0001_initial.sql` to the local D1 database.
3. Provide Worker bindings and secrets in the deployment environment.
4. Run `npm run typecheck`.

The Worker requires the following bindings:

- `DB`: D1 database binding for `minh-se-gap-nhau-db`.
- `MEDIA`: private R2 bucket binding for `minh-se-gap-nhau-media`.
- `REALTIME`: Durable Object namespace binding for `CoupleRealtimeRoom`.
- `JWT_SECRET`: secret text, at least 32 random bytes.
- `APPLE_CLIENT_ID`: Apple Sign In audience / bundle identifier.
- `EMAIL` and `EMAIL_FROM`: Cloudflare Email Service binding and onboarded sender.
- `APP_ORIGIN`: application callback origin used in transactional email links.

Never expose `JWT_SECRET`, provider secrets, or email credentials to the iOS app.

## API surface

- `POST /v1/auth/register`, `POST /v1/auth/login`
- `POST /v1/auth/apple`, `POST /v1/auth/refresh`, `POST /v1/auth/logout`
- `POST /v1/auth/verify-email`
- `POST /v1/auth/password-reset/request`, `POST /v1/auth/password-reset/complete`
- `GET/PATCH /v1/me`
- `POST /v1/couples`, `GET/DELETE /v1/couples/me`
- `POST /v1/invitations`, `POST /v1/invitations/redeem`
- `GET/PUT /v1/reunion`, `GET/PUT /v1/relationship`, `GET /v1/history`
- `GET/POST /v1/moments`, `DELETE /v1/moments/:id`, `GET /v1/media/:key`
- `GET /v1/realtime` (authenticated WebSocket)
- `POST /v1/cleanup/retry`

All couple-scoped reads and writes derive the active couple from the authenticated user on the server. Clients cannot submit an arbitrary couple ID to access another couple's data.

## Current implementation boundaries

- Email/password registration and recovery require Cloudflare Email Service to be enabled for a verified sending domain. Workers Free can send only to verified destination addresses; sending to arbitrary users requires Workers Paid.
- Apple Sign In requires the Apple client ID and app capability configuration.
- Google Sign In still needs the native OAuth callback/exchange flow and provider credentials.
- The SwiftUI app still uses the old Supabase client at this checkpoint; the client migration is a separate required phase.
- Production deployment and two-device acceptance tests are not complete.

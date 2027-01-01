# Cloudflare backend

This directory contains the active backend for Mình Sẽ Gặp Nhau. Supabase is not used by this branch.

## Deployed resources

- Worker: `minh-se-gap-nhau-api`
- D1: `minh-se-gap-nhau-db` (APAC location hint)
- R2: `minh-se-gap-nhau-media` (private bucket)
- Durable Object: one `CoupleRealtimeRoom` per couple
- Cron: `*/5 * * * *` for cleanup retry and expired authentication artifact pruning

## Local setup

1. Install dependencies with `npm install`.
2. Apply all SQL files in `migrations/` to a local D1 database, in lexical order.
3. Configure Worker bindings and secrets in the local/deployment environment.
4. Run `npm run typecheck` and `npm run build`.

Required bindings:

- `DB`: D1 database `minh-se-gap-nhau-db`.
- `MEDIA`: private R2 bucket `minh-se-gap-nhau-media`.
- `REALTIME`: Durable Object namespace for `CoupleRealtimeRoom`.
- `JWT_SECRET`: secret text with at least 32 random bytes.
- `APPLE_CLIENT_ID`: Apple Sign In audience / bundle identifier.
- `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `GOOGLE_REDIRECT_URI`: Google OAuth Authorization Code + PKCE.
- `EMAIL`, `EMAIL_FROM`, `APP_ORIGIN`: email verification and password recovery delivery.

Never expose Worker secrets or provider credentials to the iOS app or source control.

## API surface

- `GET /health`
- `POST /v1/auth/register`, `POST /v1/auth/login`, `POST /v1/auth/apple`
- `GET /v1/auth/google/start`, `GET /v1/auth/google/callback`, `POST /v1/auth/google/exchange`
- `POST /v1/auth/refresh`, `POST /v1/auth/logout`, `POST /v1/auth/verify-email`
- `POST /v1/auth/password-reset/request`, `POST /v1/auth/password-reset/complete`, `POST /v1/auth/password/update`
- `GET/PATCH /v1/me`, `POST/DELETE /v1/me/avatar`
- `POST /v1/couples`, `GET/DELETE /v1/couples/me`
- `POST /v1/invitations`, `POST /v1/invitations/redeem`
- `GET/PUT /v1/reunion`, `GET/PUT /v1/relationship`, `GET /v1/history`
- `GET/POST /v1/moments`, `DELETE /v1/moments/:id`, `GET /v1/media/:key`
- `GET /v1/realtime` (authenticated WebSocket)
- `POST /v1/cleanup/retry`

All couple-scoped routes derive membership from the authenticated user. The client cannot select an arbitrary couple ID to access another space.

## Known implementation boundaries

- Email/password registration and recovery fail closed until a working verified sender is configured. Check current Cloudflare Email Service plan and recipient restrictions before enabling public registration.
- Apple Sign In source is implemented; App ID capability and a live identity-token test remain release gates.
- Google OAuth Authorization Code + PKCE source is implemented; owner-supplied Google OAuth credentials and a live callback test remain release gates.
- Worker URL is `https://minh-se-gap-nhau-api.brontran97.workers.dev`. The workers.dev subdomain has been enabled; HTTP health and authenticated runtime flows still require independent verification.
- D1 schema and Worker API have passed the latest CI type-check/build and SQLite migration validation. This does not replace deployed integration tests.
- Two-account/two-device synchronization, R2 media privacy and unlink/retry acceptance tests are not yet complete.

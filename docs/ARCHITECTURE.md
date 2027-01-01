# Architecture

## Decision

The product is a native iOS app implemented in SwiftUI with a WidgetKit extension. Cloudflare is the sole backend platform for application data, authentication, media and realtime synchronization.

## Components

### iOS application

- SwiftUI for navigation, screens, forms and app state.
- AVFoundation for camera-first Moments capture.
- PhotosUI for photo-library selection.
- URLSession for authenticated Cloudflare Workers API requests.
- Security Keychain for refresh-token persistence.
- URLSessionWebSocketTask for realtime events.
- App Group shared container for widget snapshots.
- WidgetKit for home-screen and Lock Screen countdown widgets.
- AuthenticationServices for native Apple Sign In and Google OAuth browser flow.

### Cloudflare backend

- Workers: versioned JSON API, authentication, authorization, business rules and scheduled cleanup.
- D1: SQLite relational database for accounts, sessions, profiles, couples, invitations, dates, histories, moment metadata and cleanup jobs.
- R2: private object storage for profile avatars and couple-scoped Moments images.
- Durable Objects: one WebSocket room per couple for realtime invalidation events.
- Cron Triggers: retry pending media cleanup jobs and prune expired authentication artifacts.

The D1 primary location hint and R2 location hint are APAC. Worker Smart Placement is enabled to reduce round trips to the regional database.

## Authentication and account identity

- Every partner has an independent account and user ID.
- Email/password uses PBKDF2-SHA-256 password hashes, one-time email verification tokens and password-reset tokens. Tokens are stored as SHA-256 hashes in D1.
- Apple Sign In validates the Apple identity token against Apple's JWKS, issuer, audience, expiry and per-request nonce.
- Google Sign In uses Authorization Code + PKCE through ASWebAuthenticationSession. The Worker validates Google identity tokens and nonce, then returns a short-lived one-time exchange code to the app.
- Access tokens are short-lived HS256 JWTs. Refresh tokens are random, rotated on use, and stored as hashes in D1. The app stores only the refresh token in Keychain.
- Provider secrets and JWT signing secrets remain in Worker secrets. Never ship them in the iOS app.
- Editable display name and avatar are stored per authenticated user, never in a couple-wide profile row.
- Local profile cache keys and avatar directories remain scoped by authenticated user ID.

## Pairing and membership

- A share link uses minhsegapnhau://pair?token=<raw-token>.
- The Worker generates a 256-bit random token, stores only its SHA-256 hash, and returns the raw token once. Invitations expire after 24 hours and are single-use.
- D1 enforces at most two active members per couple with a trigger and at most one active couple per account with a partial unique index.
- All couple-scoped Worker routes derive the active couple from the authenticated user. Clients cannot choose an arbitrary couple ID to access another space.
- Invitation redemption updates the invitation and inserts membership in one D1 batch. Database constraints reject a third member or a user already paired elsewhere.

## Data model

All identifiers are UUID strings and timestamps are UTC ISO-8601 strings.

### users, sessions and profiles

- users: email, password hash, Apple subject, Google subject, email verification state and account lifecycle.
- sessions: hashed refresh tokens, expiry and revocation timestamps.
- profiles: per-account display name and private avatar object key.
- profile_locations: optional personal location record containing city/locality, administrative region, country and ISO country code, coarse two-decimal coordinates, IANA timezone identifier and update timestamp. It is preserved on unlink.
- email_tokens: hashed, expiring, single-use verification and password-reset tokens.
- oauth_states and oauth_codes: short-lived PKCE state and one-time native app exchange codes.

### couples, couple_members and invitations

A couple has at most two active members. Each account can belong to at most one active couple. Invitations are high-entropy, hashed at rest, expiring and single-use.

### reunion_plans and reunion_history

One active reunion plan per couple. Store UTC instant, IANA timezone ID and local wall-clock context. SQLite triggers append history atomically on insert or update using an idempotent operation ID.

### relationship_profiles and relationship_history

One relationship start date per couple. Store a calendar date-only string and timezone ID. SQLite triggers append immutable history atomically. Calculate calendar years/months/days in the agreed timezone; never divide elapsed seconds by 86,400 to derive calendar days.

### moments

Private photo-post metadata includes couple ID, author user ID, R2 object key, content type, optional caption, optional place label, location-sharing choice and creation timestamp. The MVP stores one image per post.

### cleanup_jobs

A cleanup receipt records the requesting account, couple identifier, status, attempts and timestamps. The couple identifier is retained only as operational metadata; the job completes after the Worker deletes every R2 object under the couple's Moments prefix.

## Critical transactions and invariants

### Pairing

- Validate invitation hash, expiry and unused state.
- Atomically mark invitation redeemed and insert the second membership.
- D1 trigger and unique index enforce the two-member and one-active-couple constraints even under concurrent requests.

### Shared date updates

- Derive couple membership from the authenticated user.
- Require an idempotent operation ID.
- Update the current plan and append history through D1 triggers in the same database transaction.
- Publish a Durable Object invalidation event only after the database mutation commits.

### Publish a Moment

- Validate content type and enforce a 5 MB upload ceiling.
- Validate JPEG/PNG/WebP file signatures, not only the request header.
- Store image in private R2 under moments/<couple-id>/<moment-id>.
- Insert metadata only after the object upload succeeds; remove the object if metadata insertion fails.
- Realtime notification contains event metadata only, never image bytes.

### Unlink and cleanup

- In one D1 batch, create a cleanup job, delete invitations, Moments metadata, reunion and relationship data/history, audit rows, memberships and the couple.
- Personal accounts, profiles and profile avatars remain.
- The Worker removes all R2 objects under the former couple's Moments prefix. The cleanup job is retryable and idempotent; a failed deletion never reports cleanup_complete.
- Cron runs every five minutes to resume interrupted cleanup jobs.
- After unlink, the former members immediately lose authorization to the old couple's data even if R2 deletion is still pending.

## Realtime and widgets

- Each couple has one Durable Object WebSocket room.
- Worker validates the access token and active membership before connecting a socket.
- Mutations publish invalidation events to the room after D1 commits; clients then fetch canonical state from the API.
- On a confirmed remote reunion update, persist a compact versioned widget snapshot in the App Group and reload WidgetKit timelines.
- WidgetKit controls refresh cadence. Do not promise per-second widget refresh.
- Do not expose private photos in widgets.

## Location privacy

- No background location permission or location history.
- Ask for foreground location only after the user enables location for the current post.
- Store a human-readable place label; precise coordinates are not required for MVP.
- Remove embedded EXIF GPS metadata unless the user explicitly includes location in the post.

## Operational boundaries

- D1 migrations are in backend/cloudflare/migrations/.
- Worker source is in backend/cloudflare/src/.
- Worker secrets are configured in Cloudflare and never committed.
- Google OAuth requires a client ID and client secret from the owner's Google Cloud project.
- Email/password verification and password recovery require a configured outbound email sender. Cloudflare Email Service needs a verified sending domain; arbitrary recipient delivery is not available on Workers Free.
- No hosted two-account/device acceptance test is complete until Apple/Google credentials and email delivery are configured and the iOS build passes.


## Profile location, timezone and partner distance

- Each account may manually select a city or locality from MapKit search. A profile location is personal profile data, not couple-owned data.
- Store only city/locality, administrative region, country name and ISO country code, a latitude/longitude rounded to two decimal places, an IANA timezone identifier, and the update timestamp.
- Never persist a street address, building number, exact GPS coordinate, background location stream, or location history for this feature.
- `PUT /v1/me/location` and `DELETE /v1/me/location` are authenticated self-service routes. The Worker validates the country code, coordinate ranges and coarse coordinate precision, and IANA timezone identifier.
- `GET /v1/couples/me` returns the two active members' public-to-partner profile fields and optional coarse location only to an authenticated member of that active couple. It never returns member email addresses.
- The iOS client calculates approximate straight-line distance with the Haversine formula. The UI must label this as an estimate, not road or travel distance.
- The client calculates each member's current local clock and UTC offset from the stored IANA timezone at render time, so daylight-saving transitions are respected.
- Location changes publish an invalidation event only; the event contains no location payload. Both clients then refetch canonical membership data.
- On unlink, access to the former partner's location is revoked with couple membership. The user's own profile location is preserved, like their display name and avatar, because it is personal account data.
- Location selection is user-initiated. No background tracking, automatic periodic updates, or location history is implemented.

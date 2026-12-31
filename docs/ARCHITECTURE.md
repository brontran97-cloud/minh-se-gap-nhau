# Architecture

## Decision

The product is a native iOS app implemented in SwiftUI, with a WidgetKit extension. The backend is Supabase. Do not replace this with a web-only or React wrapper implementation without an explicit product decision.

## Components

### Authentication and account identity

- Supabase Auth is the identity source; every person signs in with an independent user ID.
- Supported entry points: native Sign in with Apple (ID token + per-request nonce), Google OAuth through the Supabase Swift SDK, and email/password registration and sign-in.
- Email registration requires a verified email before the account is treated as ready. Password reset uses the app callback URL.
- Store editable display name and avatar in `profiles.user_id`, never in a couple-wide profile row.
- Local profile cache keys and avatar directories are scoped by authenticated user ID. Signing out and switching accounts must not expose the previous account's local profile.
- Apple Sign In capability must be enabled for bundle ID `vn.brontran.minhsegapnhau` in the Apple Developer account. Register that App ID in Supabase Auth's Apple provider configuration.
- Enable Google in Supabase Auth and register `minhsegapnhau://auth-callback` in the Supabase redirect allow list. Keep provider secrets in the Supabase dashboard; never in the iOS app.

### Pairing invitation links and unlinking

- A share link uses `minhsegapnhau://pair?token=<raw-token>`; the app validates the token format and retains the pending invitation through sign-in.
- Generate a 256-bit random token on device; store only its SHA-256 hash in the database. The token is single-use and expires after 24 hours.
- A successful redemption is performed by an authenticated transaction. A couple has at most two active members and each user can belong to at most one active couple.
- Unlinking is explicit and atomic: enqueue a caller-owned Storage cleanup job, deactivate both memberships, delete invitations and all shared Moments/reunion/relationship data, then delete the couple row. A retryable Edge Function removes the private media. Authentication accounts, personal profiles and profile avatars remain. Uploads and shared writers serialize against the unlink lock. See `docs/UNLINK_CLEANUP.md`.
- Cleanup receipts contain no couple ID or Storage paths after completion; they are retained to make lost-response retries idempotent. Active membership checks must be used by all RLS helpers and repositories.
- Custom-scheme invite links require the app to be installed. A universal HTTPS link requires a verified domain and Associated Domains configuration, which is not configured in this repository yet.


### iOS app

- SwiftUI for navigation, screens, forms and app state.
- AVFoundation for the in-app camera capture experience.
- PhotosUI for photo-library selection.
- Supabase Swift SDK for Auth, Postgres access, private Storage and Realtime subscriptions.
- App Group shared container for widget snapshots.
- WidgetKit for home-screen and Lock Screen countdown widgets.
- APNs for event-driven notifications where needed.

### Backend

- Supabase Auth: identity and sessions.
- PostgreSQL: couples, memberships, invitations, reunion plan, relationship profile, history and moment metadata.
- Realtime: publish authorized plan, profile and moment changes to the two members.
- Row Level Security: enforce couple isolation at the database boundary.
- Private Supabase Storage bucket: couple-scoped media objects.
- SQL functions / transactions: atomic pairing, plan update + history append, relationship-date update + history append and membership validation.

## Typography and content semantics

- Native app font roles live in `ios/MinsSeGapNhau/Shared/AppTypography.swift`.
- Use semantic SwiftUI text styles so Dynamic Type and accessibility settings can enlarge text.
- Use a serif face for display/page/section headings and the system sans-serif for body text, controls and metadata.
- Keep small labels and timestamps subordinate, but do not reduce essential reading copy to decorative microtext.
- The web prototype uses Fraunces + DM Sans and a shared CSS type scale. Its pages have a semantic H1/H2/H3 hierarchy, page title, description and social-share metadata.
- SEO metadata is meaningful only for the web surface. Native app discovery is handled separately through App Store metadata (ASO).

## Data model

### couples, couple_members, invitations

Retain the initial MVP schema. A couple has at most two members; each account can belong to at most one active couple. Invitations are high-entropy, hashed at rest, expiring and single-use.

### reunion_plans

One active plan per couple. Store UTC timestamp plus IANA timezone ID and local wall-clock context. Each successful update appends a history row in the same transaction.

### relationship_profiles

One row per couple:
- couple_id: uuid primary key references couples
- relationship_start_date: date not null
- timezone_id: text not null
- updated_by: uuid references auth.users
- updated_at: timestamptz not null

The start date is a calendar date, not an instant. Interpret it in the couple's agreed relationship-calendar timezone. Do not calculate elapsed days by dividing seconds by 86,400.

### relationship_history

Append-only audit entries for relationship start-date changes:
- id: uuid primary key
- couple_id: uuid references couples
- actor_user_id: uuid references auth.users
- previous_start_date: date nullable
- new_start_date: date not null
- timezone_id: text not null
- created_at: timestamptz not null

The date update and history insert must occur in one database transaction.

### moments

Private photo-post metadata:
- id: uuid primary key
- couple_id: uuid references couples
- author_user_id: uuid references auth.users
- storage_key: text not null
- caption: text nullable, bounded length
- place_label: text nullable, bounded length
- location_shared: boolean not null default false
- created_at: timestamptz not null
- deleted_at: timestamptz nullable

The MVP stores at most one image per post. Media must be stored in a private bucket. Object keys must be scoped to the couple and must not be treated as authorization by themselves. The backend derives the couple from authenticated membership; it must never trust a client-supplied couple ID.

## Critical transactions

### Pairing

Preconditions:
- Caller is authenticated.
- Invitation exists, is not expired, not redeemed and has one available member slot.
- Invited user is not already paired.

Atomic operation:
- Lock invitation and couple rows.
- Verify constraints again.
- Insert second membership.
- Mark invitation redeemed.

Postconditions:
- Couple has exactly two members.
- Invitation cannot be redeemed again.
- Both users can access shared couple data under RLS.

### Set / reschedule reunion

Preconditions:
- Caller is an active member.
- Timestamp and timezone are valid.
- Couple has at most one plan.

Atomic operation:
- Insert or update the single plan.
- Append a history row in the same transaction.
- Set actor and server timestamp.

Postconditions:
- Both members observe the same plan.
- Every successful update has exactly one corresponding history row.

### Set relationship start date

Preconditions:
- Caller is an active member.
- Date is a valid calendar date.
- Couple membership is active.

Atomic operation:
- Upsert the one relationship profile row.
- Append relationship-history entry.
- Set actor and server timestamp.

Postconditions:
- Both members calculate the same relationship duration using the couple timezone.
- Every successful change has one immutable history entry.

### Publish a moment

Preconditions:
- Caller is an active member.
- Image content type and size are validated.
- Caption and place label are within configured limits.
- Place sharing is explicitly enabled by the author when location is present.

Atomic operation:
- Upload image to private storage under a couple-scoped key.
- Insert moment metadata.
- Publish a Realtime event after the database row is committed.
- Optionally notify the partner according to their notification preferences.

Postconditions:
- Only the two authenticated couple members can request the media.
- Failed uploads leave no visible moment row.
- Deletion removes metadata and private media through a controlled server operation.

## Date and anniversary rules

- Reunion plan: store the absolute instant as UTC timestamptz, preserve IANA timezone ID and local wall-clock context.
- Relationship start: store as a date-only value in the couple's agreed timezone.
- Elapsed duration: calculate calendar years/months/days and total calendar days in that timezone.
- Monthly anniversary: retain the original day-of-month; clamp to the final valid day in shorter months (e.g. the 31st becomes the 28th/29th/30th).
- February 29 anniversary: use February 28 in non-leap years.
- Test month-end, leap-year, timezone and year-boundary cases.

## Realtime and widgets

- Realtime subscriptions update the foreground app state for plans, relationship profile and moments.
- On a confirmed remote reunion update, persist a compact, versioned widget snapshot in the App Group and call WidgetCenter reload timelines.
- The app may tick the reunion countdown every second while foregrounded.
- WidgetKit controls refresh cadence. Do not promise per-second widget refresh.
- Do not expose private photos in widgets until media privacy and local caching rules are explicitly implemented.

## Location privacy

- The moments feature does not require background location.
- Ask for foreground location only after the user enables location for the current post.
- Store a human-readable place label by default; precise coordinates are not required for MVP.
- Remove embedded EXIF GPS metadata unless the user explicitly includes location in the post.
- No location history, live map, geofencing or passive tracking.

## Security

- RLS enabled on every user-facing table.
- Membership checks use trusted database relationships, not client-supplied couple IDs alone.
- Private Storage policies must validate the authenticated user against the couple membership represented by the object key.
- Invitation token is high entropy, hashed at rest, single-use, short-lived and rate-limited.
- No service-role key in the iOS app.
- History is append-only for clients; no client update/delete policies.
- Validate all mutation inputs in database functions as well as client UI.

## Observability and recovery

- Include request / operation IDs for pairing, plan mutations, relationship-date mutations and moment uploads.
- Make retries idempotent where possible.
- Reconcile after ambiguous network outcomes by reading canonical server state before retry.
- Keep database migrations and Edge Functions in the standard `backend/supabase/` CLI directory.

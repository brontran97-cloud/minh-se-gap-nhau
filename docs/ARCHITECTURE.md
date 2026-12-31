# Architecture

## Decision
The product is a native iOS app implemented in SwiftUI, with a WidgetKit extension. The backend is Supabase. Do not replace this with a web-only or React wrapper implementation without an explicit product decision.

## Components

### iOS app
- SwiftUI for navigation, screens, forms, and app state.
- Supabase Swift SDK for Auth, Postgres access, and Realtime subscriptions.
- App Group shared container for the widget snapshot.
- WidgetKit for home-screen and Lock Screen countdown widgets.
- APNs for event-driven notifications where needed.

### Backend
- Supabase Auth: identity and sessions.
- PostgreSQL: couples, memberships, invitations, reunion plan, and history.
- Realtime: publish plan and membership changes to the two authorized clients.
- Row Level Security: enforce couple isolation at the database boundary.
- SQL functions / transactions: atomic pairing and plan update + history append.

## Data model (initial)

### couples
- id: uuid primary key
- created_at: timestamptz not null
- created_by: uuid references auth.users

### couple_members
- couple_id: uuid references couples
- user_id: uuid references auth.users
- role: text constrained to 'member'
- joined_at: timestamptz not null
- primary key (couple_id, user_id)
- Unique membership invariant: a user belongs to at most one active couple in MVP.
- A database constraint/trigger must enforce no more than two members per couple; do not rely on client validation.

### invitations
- id: uuid primary key
- couple_id: uuid references couples
- token_hash: text unique
- created_by: uuid references auth.users
- expires_at: timestamptz
- redeemed_at: timestamptz nullable
- redeemed_by: uuid nullable

Store only a hash of a high-entropy invitation token. Redemption must be atomic, single-use, and expiry checked server-side.

### reunion_plans
- id: uuid primary key
- couple_id: uuid unique references couples
- title: text nullable
- reunion_at: timestamptz not null
- timezone_id: text not null
- local_datetime: timestamp without time zone not null
- updated_by: uuid references auth.users
- updated_at: timestamptz not null

The unique couple_id enforces one active plan per couple. Keep UTC instant plus IANA timezone and local wall-clock context.

### reunion_history
- id: uuid primary key
- couple_id: uuid references couples
- plan_id: uuid references reunion_plans
- actor_user_id: uuid references auth.users
- previous_reunion_at: timestamptz nullable
- new_reunion_at: timestamptz not null
- previous_timezone_id: text nullable
- new_timezone_id: text not null
- created_at: timestamptz not null

## Critical transactions

### Pairing
Preconditions:
- Caller is authenticated.
- Invitation exists, is not expired, not redeemed, and has one available member slot.
- Invited user is not already paired.

Atomic operation:
- Lock invitation and couple rows.
- Verify constraints again.
- Insert second membership.
- Mark invitation redeemed.

Postconditions:
- Couple has exactly two members.
- Invitation cannot be redeemed again.
- Both users can access the shared couple data under RLS.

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

## Time handling
- Store the absolute instant as UTC timestamptz.
- Store IANA timezone ID, such as Asia/Ho_Chi_Minh, and local wall-clock input.
- Render local time in the device's selected/display timezone, with an explicit timezone label when partners differ.
- Never compute a persisted reunion instant from an ambiguous timezone-free timestamp.

## Realtime and widgets
- Realtime subscription updates the foreground app state.
- On a confirmed remote update, persist a compact, versioned widget snapshot in the App Group and call WidgetCenter reload timelines.
- The app may tick the countdown every second while foregrounded.
- WidgetKit controls refresh cadence. Do not promise per-second widget refresh; timer-style widget date rendering can count down within system capabilities.

## Security
- RLS enabled on every user-facing table.
- Membership checks use trusted database relationships, not client-supplied couple IDs alone.
- Invitation token is high entropy, hashed at rest, single-use, short-lived, and rate-limited.
- No service-role key in the iOS app.
- History is append-only for clients; no client update/delete policies.
- Validate all mutation inputs in database functions as well as client UI.

## Observability and recovery
- Include request / operation IDs for pairing and plan mutations.
- Make retries idempotent where possible.
- Reconcile after ambiguous network outcomes by reading canonical server state before retry.
- Keep database migrations in backend/migrations/.

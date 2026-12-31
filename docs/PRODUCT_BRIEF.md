# Product Brief

## Product
**Mình Sẽ Gặp Nhau** is a synchronized, two-person space for long-distance couples. Its central purpose is to make the next reunion date tangible and visible on both partners' iPhones.

## Primary users
Two partners who are physically separated and want one shared source of truth for the next planned reunion.

## Core user journey
1. Partner A creates a couple space.
2. Partner A shares a one-time invite code or QR code.
3. Partner B joins; the couple becomes paired.
4. Either partner sets the next reunion date, time, and timezone context.
5. Both apps receive the same update.
6. Both partners see the countdown in the app and widgets.
7. If the plan changes, the change is synchronized and appended to the audit history.

## MVP features
- Pair exactly two accounts with invite code / QR.
- Shared reunion date and time.
- Realtime synchronization.
- Foreground countdown.
- iOS home-screen and Lock Screen widgets.
- Rescheduling history with actor and timestamps.

## Explicit exclusions
No chat, photos, memory timeline, love letters, social feed, payments, public profiles, or group spaces in MVP.

## UX principles
- Vietnamese interface copy.
- Mature, minimal, emotionally warm; never childish or cartoon-like.
- Romantic Luxury 2026 palette: warm ivory, burgundy, dusty rose, charcoal brown.
- The countdown is the primary screen and primary action.
- Clear offline, syncing, conflict, and empty states.
- Respect iOS safe areas, Dynamic Type, VoiceOver, and dark appearance.

## Product invariants
- A couple has exactly two active members.
- At most one active reunion plan exists per couple.
- Only authenticated members of that couple can read or change its plan/history.
- Every successful plan change produces one history record in the same database transaction.
- A client never treats a locally queued change as server-confirmed.
- A widget displays the latest successfully synchronized snapshot available to the device; it is not a realtime transport.

## Success criteria
A couple can pair two iPhones, set a date once, see the same date on both devices, and understand who changed it when the date is rescheduled.

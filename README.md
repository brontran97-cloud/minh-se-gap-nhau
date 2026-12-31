# Mình Sẽ Gặp Nhau

A private-by-design space for two people in a long-distance relationship to plan their next reunion and keep the countdown in sync.

## Product direction

- Native iOS app built with SwiftUI.
- Shared couple space for exactly two paired accounts.
- One active reunion date/time, synchronized between both partners.
- Countdown in the app and iOS home-screen / Lock Screen widgets.
- Auditable rescheduling history: who changed the date, when, and from/to values.
- Mature **Romantic Luxury 2026** visual direction: warm ivory, burgundy, dusty rose, and charcoal brown.

## MVP scope

1. Pair two accounts using an invite code or QR code.
2. Set one shared reunion date and time.
3. Synchronize changes between both members.
4. Show a live countdown in the foreground app.
5. Provide WidgetKit widgets for both iPhones.
6. Keep a rescheduling history.

Out of scope for MVP: chat, photo albums, memories, scheduled letters, social feed, payments, and multi-couple groups.

## Architecture

- iOS: SwiftUI + WidgetKit + App Groups.
- Backend: Supabase Auth, PostgreSQL, Realtime, and Row Level Security.
- Notifications: APNs (only when required by a user-facing event).
- Store instants in UTC; retain the IANA timezone identifier and local-time context for display/audit.

## Repository layout

```text
ios/
  MinsSeGapNhau/
    App/
    Features/
      Countdown/
      Couple/
      Reunion/
      History/
    Shared/
    Services/
  MinsSeGapNhauWidgets/
backend/
  migrations/
docs/
.100x/
```

## Status

The repository is initialized with the product brief, architecture decisions, acceptance criteria, and a minimal SwiftUI core slice. Native build and device verification require an Apple/Xcode environment and are not claimed as passed.

## Language convention

- User-facing product: Vietnamese.
- Source code, identifiers, folder names, and technical documentation: English.

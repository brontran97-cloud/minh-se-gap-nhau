# Mình Sẽ Gặp Nhau

A private-by-design space for exactly two people in a long-distance relationship: plan the next reunion, count how long the relationship has lasted, celebrate monthly/yearly milestones and share private photo moments.

## Product direction

- Native iOS app built with SwiftUI.
- Exactly two paired accounts in one private couple space.
- One shared next-reunion date/time and synchronized countdown.
- Relationship duration in calendar years, months, days and total days.
- Monthly and yearly anniversary milestones with optional reminders.
- Private one-photo moments with an optional caption and per-post place sharing.
- Combined couple avatar built from both partners' real profile photos.
- Home-screen and Lock Screen widgets; refresh follows WidgetKit scheduling and is not promised every second.
- Mature Romantic Luxury 2026 direction: warm ivory, muted plum/burgundy, dusty rose, sage and midnight plum.

## MVP scope

1. Pair two accounts using a one-time invite code or QR.
2. Set and synchronize one shared reunion date/time.
3. Count down in the foreground app and show a widget snapshot on both iPhones.
4. Set one shared relationship start date and display years/months/days plus total days.
5. Show monthly and yearly anniversaries, including month-end and leap-year handling.
6. Capture one photo or select one from the library, add an optional caption and optionally share a place label with the paired partner.
7. Keep a private chronological moments feed for the two paired accounts.
8. Record who changed the reunion date or relationship start date and when.

Out of scope for MVP: chat, public social feed, public profiles, multi-album photo management, video posts, scheduled letters, background/live location tracking, public maps, payments, ads, and multi-couple groups.

## Authentication and pairing

- Each partner has an independent Apple, Google or email/password account.
- Editable name and avatar are stored per authenticated user.
- The first partner shares a one-time app link; the second partner opens it, signs in and confirms pairing.
- Each active private space is limited to exactly two accounts. Either member can explicitly unlink; this permanently deletes all shared Moments, reunion and relationship data while retaining both authentication accounts, personal profiles and profile avatars. A retryable worker removes private images. See [unlink cleanup](docs/UNLINK_CLEANUP.md).
- Invite links use the `minhsegapnhau://pair` URL scheme and require the app to be installed. HTTPS universal links need a verified domain and are not configured yet.

## Privacy and safety

- Location is opt-in for an individual photo only; no background tracking or location history.
- Photo media is private in R2 and accessible only through authenticated Worker routes.
- Remove embedded EXIF location metadata unless the user intentionally attaches a location to that specific post.
- Never trust a couple ID supplied by the client as proof of access; derive active membership from D1 on every couple-scoped request.

## Typography and accessibility

- Native text styles are centralized in ios/MinsSeGapNhau/Shared/AppTypography.swift.
- Display and section headings use a serif system style; controls and reading copy use the system sans-serif.
- Semantic SwiftUI text styles preserve Dynamic Type scaling and iOS accessibility settings.
- The web prototype uses Fraunces + DM Sans with a consistent display / heading / body / caption scale and Vietnamese page metadata.

## Architecture

- iOS: SwiftUI + AVFoundation + PhotosUI + WidgetKit + App Groups.
- Backend: Cloudflare Workers, D1, R2 and Durable Objects WebSockets. Authentication, authorization and session rotation are implemented in the Worker.
- Notifications: APNs for explicit partner activity and optional milestone reminders.
- Store event timestamps in UTC with IANA timezone context. Store the relationship start as a date-only value in the couple's agreed calendar timezone.

## Repository layout

```text
ios/
  Configuration/
    Debug.xcconfig
    Release.xcconfig
    Shared.xcconfig
    Cloudflare.local.xcconfig.example
  MinsSeGapNhau/
    App/
    Core/
      Backend/
      Configuration/
    Features/
      Authentication/
      Countdown/
      Moments/
      Relationship/
    Services/
    Shared/
  MinsSeGapNhauTests/
  MinsSeGapNhauWidgets/
backend/
  cloudflare/
    migrations/
    src/
      index.ts
docs/
.100x/
.github/
  workflows/
```

## Status

The Cloudflare feature branch contains D1 migrations 0001–0007, a Workers API, private R2 media handling, Durable Objects realtime, scheduled retryable cleanup for shared Moments and personal avatars, and the SwiftUI API client. Application-source CI #469 passed 25 Workerd tests and 40 XCTest; current PR-head CI #472 also passed both jobs. Production D1 still has only the pre-hardening schema and the latest Worker is not deployed. Hosted Cloudflare failure tests, live providers and two-device acceptance remain release gates.

## Language convention

- User-facing product: Vietnamese.
- Source code, identifiers, folder names and technical documentation: English.

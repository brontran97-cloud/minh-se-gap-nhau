# Product Brief

## Product
**Mình Sẽ Gặp Nhau** is a private, synchronized two-person space for long-distance couples. It makes the next reunion tangible, celebrates the time already spent together and gives both partners a private way to share small moments from their day.

## Primary users
Exactly two partners who are physically separated and want one shared source of truth for their relationship milestones, reunion plan and private photo moments.

## Core user journey
1. Partner A creates a private couple space.
2. Partner A shares a one-time invite code or QR code.
3. Partner B redeems it; the couple becomes paired.
4. Both partners set or confirm the relationship start date.
5. Either partner sets the next reunion date/time.
6. Both apps receive the same updates.
7. Both partners see the countdown and relationship duration.
8. Either partner opens Moments, captures a photo immediately, reviews it, optionally adds one short caption/place label, and sends it privately to the partner.
9. The recipient sees the new photo in the shared private moments feed; this is a photo-sharing surface, not a chat conversation.
10. Monthly/yearly anniversaries are calculated and can trigger personal reminders.
11. If shared dates change, the change is synchronized and appended to audit history.

## MVP features
- Pair exactly two accounts with invite code / QR.
- Shared reunion date and time with realtime synchronization.
- Foreground countdown and iOS home-screen / Lock Screen widget.
- Relationship start date and elapsed calendar years/months/days plus total days.
- Monthly/yearly anniversaries, including short-month and leap-year rules.
- Private one-photo moments with camera-first capture, Photos library fallback, optional caption and optional place label.
- Private chronological moments feed available only to the two members.
- History for reunion-date and relationship-start-date changes.
- Shared couple identity using both real profile photos.

## Explicit exclusions
No text chat, public social feed, public profiles, video posts, multi-album photo library, scheduled letters, payments, ads, background location tracking, live location maps or group spaces.

## UX principles
- Vietnamese interface copy.
- Mature, minimal, emotionally warm; never childish or cartoon-like.
- Zenly-inspired social warmth, without cloning its map/social-feed behavior.
- The Moments tab is camera-first: opening it presents a live viewfinder and shutter, not a feed composer or multi-field posting form.
- The primary capture sequence is live camera → shutter → full-screen photo review → optional caption/place → send privately to the paired partner → return to camera.
- Camera controls include front/rear switching, flash when supported, and Photos library fallback.
- The private photo feed is secondary and opens from a compact gallery/history control.
- Romantic Luxury 2026 palette: warm ivory, muted plum/burgundy, dusty rose, sage and midnight plum.
- The reunion countdown and relationship duration are the primary emotional signals.
- Moments are intimate and private, not a public social network.
- Clear offline, syncing, permission-denied, upload, retry and empty states.
- Respect iOS safe areas, Dynamic Type, VoiceOver and dark appearance.

## Typography and content hierarchy
- Web prototype: Fraunces for expressive display headings and DM Sans for body/UI copy.
- Native iOS: use semantic system serif styles for display/page/section headings and the system sans-serif for body, controls and metadata through AppTypography.swift.
- Shared roles: Display, Page Title, Section Title, Body, Secondary, Caption and Label. Avoid arbitrary per-view font sizes.
- Use one H1 per visible page, followed by H2 section headings and H3 card headings. Keep heading order semantic; do not skip heading levels for styling.
- Web reading copy should normally be 15–16 CSS px or larger, with compact metadata kept visually subordinate and legible. Native text must respect Dynamic Type rather than forcing fixed pixel sizes.
- SEO applies to the web surface: Vietnamese page title, unique meta description, Open Graph/Twitter metadata, meaningful H1/H2 text and descriptive image alternatives. Do not claim that SEO metadata changes App Store search ranking. Native app discovery requires a separate App Store Optimization (ASO) listing.

## Product invariants
- A couple has exactly two active members.
- At most one active reunion plan exists per couple.
- Exactly one relationship start date exists per couple.
- Only authenticated members of that couple can read or change its data and moments.
- Every successful date change produces one history record in the same database transaction.
- Photo objects are private and couple-scoped.
- A location is attached only when the author opts in for a specific photo; no background tracking.
- A client never treats a locally queued change or photo as server-confirmed.
- A widget displays the latest successfully synchronized snapshot available to the device; it is not a realtime transport.

## Success criteria
A couple can pair two iPhones, set their relationship start date and next reunion, see accurate duration and monthly/yearly milestones, share a private photo moment and understand who changed either shared date. The other member receives only data authorized for that couple.

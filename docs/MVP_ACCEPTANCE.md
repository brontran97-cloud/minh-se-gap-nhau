# MVP Acceptance Criteria

## Pairing
- [ ] User A can create a couple space while authenticated.
- [ ] User A can generate and share an invite code / QR.
- [ ] User B can redeem the invite once.
- [ ] Expired, already-used, malformed and replayed invitations are rejected.
- [ ] A third member cannot join.
- [ ] A user already paired cannot silently join another couple.
- [ ] Both members can read the same couple identity.

## Reunion plan
- [ ] Either member can create the first reunion plan.
- [ ] Either member can reschedule the existing plan.
- [ ] A second active plan cannot be created for the same couple.
- [ ] Invalid dates and invalid timezone identifiers are rejected.
- [ ] Server state is canonical after offline/retry scenarios.

## Relationship duration and anniversaries
- [ ] Both members can read the same relationship start date.
- [ ] Authorized members can update the shared start date.
- [ ] UI shows calendar years, months, days and total calendar days.
- [ ] The start date is interpreted as a date-only value in the couple's agreed timezone.
- [ ] Monthly anniversaries clamp the original day-of-month to the last valid day of shorter months.
- [ ] February 29 anniversaries resolve to February 28 in non-leap years.
- [ ] Tests cover month-end, leap-year, year-boundary and timezone cases.
- [ ] Every successful start-date change appends exactly one immutable history record.
- [ ] Reminder preferences are per account and notifications are sent only to the paired member who enabled them.

## Private moments
- [ ] Selecting the Moments tab opens a live camera viewfinder as the primary screen.
- [ ] The shutter is the dominant action; the app does not start with a posting form or feed composer.
- [ ] The user can switch between front and rear cameras.
- [ ] Flash control is shown only when the active camera supports flash.
- [ ] The user can choose an existing image from Photos as a secondary action.
- [ ] Capturing or selecting a photo opens a full-screen review state.
- [ ] The review state offers retake and a single primary “Gửi ảnh” action.
- [ ] Caption is optional; sending a photo with no caption is valid.
- [ ] Place sharing is off by default and requires an explicit per-photo action.
- [ ] No background location permission is requested; there is no live map or location history.
- [ ] A sent photo returns the sender to the camera; the shared feed is opened separately.
- [ ] Media is stored in a private couple-scoped bucket.
- [ ] Only the two authenticated members can read the moment metadata or download its image.
- [ ] A moment appears in the partner's feed through Realtime after server confirmation.
- [ ] Upload errors do not create visible orphan posts; retries are idempotent.
- [ ] Embedded EXIF GPS metadata is removed unless the author explicitly chose to share location.
- [ ] The author can delete their own moment; deletion removes the associated private media.
- [ ] Optional partner notifications respect per-account preferences.
- [ ] Camera permission denial leaves Photos library selection available.
- [ ] The prototype/native local-only state is clearly labeled until private server sync is implemented.

## Typography and accessibility
- [ ] Web uses Fraunces for display headings and DM Sans for body/UI text.
- [ ] Every visible web page has one H1 followed by a logical H2/H3 hierarchy.
- [ ] Web body text remains at least 15–16 CSS px on phone layouts; compact metadata remains subordinate but readable.
- [ ] Page title, unique Vietnamese description and Open Graph/Twitter metadata are present.
- [ ] Native app uses AppTypography semantic styles for headings, reading text, captions and labels.
- [ ] Native text respects Dynamic Type; headings expose semantic header traits to VoiceOver.
- [ ] Light and dark appearances preserve sufficient contrast.

## Synchronization
- [ ] A change by member A appears in member B's foreground app through Realtime.
- [ ] Reconnect triggers canonical state reconciliation.
- [ ] Duplicate delivery does not create duplicate history entries or moments.
- [ ] UI distinguishes saving, confirmed, offline and failed states.

## Countdown and widgets
- [ ] Foreground countdown is correct across day/hour/minute/second boundaries.
- [ ] Past reunion timestamps display a deliberate elapsed / completed state.
- [ ] Widget snapshot is updated only after server confirmation.
- [ ] Widget opens the app to the reunion screen.
- [ ] Home-screen and Lock Screen widget layouts remain readable in light and dark appearance.
- [ ] No promise of per-second WidgetKit refresh is made.

## History
- [ ] Every successful reunion create/update appends exactly one history entry.
- [ ] Every successful relationship start-date change appends exactly one history entry.
- [ ] History identifies the actor and server timestamp.
- [ ] Members can read history but cannot mutate or delete it.
- [ ] Failed writes create no history row.

## Security
- [ ] RLS blocks a non-member from reading another couple's records.
- [ ] RLS blocks a non-member from changing plan/history/moments.
- [ ] Private Storage blocks non-members from downloading another couple's media.
- [ ] No privileged backend key is shipped in the app.
- [ ] Pairing redemption is atomic and single-use.

## Release gate
- [ ] Xcode build succeeds.
- [ ] Unit tests cover date arithmetic, countdown states, image validation and invitation validation.
- [ ] Integration tests cover RLS, pairing race, plan update + history atomicity and private media access.
- [ ] Two physical iPhones verify synchronization and moments delivery.
- [ ] Camera/photo permissions, App Group entitlement and WidgetKit behavior are verified on device.
- [ ] TestFlight signing and App Group entitlement are configured.

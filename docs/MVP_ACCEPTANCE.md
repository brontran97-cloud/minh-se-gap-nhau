# MVP Acceptance Criteria

## Pairing
- [ ] User A can create a couple space while authenticated.
- [ ] User A can generate and share an invite code / QR.
- [ ] User B can redeem the invite once.
- [ ] Expired, already-used, malformed, and replayed invitations are rejected.
- [ ] A third member cannot join.
- [ ] A user already paired cannot silently join another couple.
- [ ] Both members can read the same couple identity.

## Reunion plan
- [ ] Either member can create the first reunion plan.
- [ ] Either member can reschedule the existing plan.
- [ ] A second active plan cannot be created for the same couple.
- [ ] Invalid dates and invalid timezone identifiers are rejected.
- [ ] Server state is canonical after offline/retry scenarios.

## Synchronization
- [ ] A change by member A appears in member B's foreground app through Realtime.
- [ ] Reconnect triggers canonical state reconciliation.
- [ ] Duplicate delivery does not create duplicate history entries.
- [ ] UI distinguishes saving, confirmed, offline, and failed states.

## Countdown and widgets
- [ ] Foreground countdown is correct across day/hour/minute/second boundaries.
- [ ] Past reunion timestamps display a deliberate elapsed / completed state.
- [ ] Widget snapshot is updated only after server confirmation.
- [ ] Widget opens the app to the reunion screen.
- [ ] Home-screen and Lock Screen widget layouts remain readable in light and dark appearance.
- [ ] No promise of per-second WidgetKit refresh is made.

## History
- [ ] Every successful create/update appends exactly one history entry.
- [ ] History identifies the actor and server timestamp.
- [ ] Members can read history but cannot mutate or delete it.
- [ ] Failed writes create no history row.

## Security
- [ ] RLS blocks a non-member from reading another couple's records.
- [ ] RLS blocks a non-member from changing plan/history.
- [ ] No privileged backend key is shipped in the app.
- [ ] Pairing redemption is atomic and single-use.

## Release gate
- [ ] Xcode build succeeds.
- [ ] Unit tests cover time conversion, countdown states, and invitation validation.
- [ ] Integration tests cover RLS, pairing race, plan update + history atomicity.
- [ ] Two physical iPhones verify synchronization and widget behavior.
- [ ] TestFlight signing and App Group entitlement are configured.

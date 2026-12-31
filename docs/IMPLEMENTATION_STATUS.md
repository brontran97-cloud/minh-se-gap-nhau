# Implementation Status

## Implemented source
- XcodeGen project specification targeting iOS 17+.
- SwiftUI app entry point and Romantic Luxury 2026 color tokens.
- Countdown screen with empty state, date/time picker, and foreground second-level countdown.
- Supabase schema migration with two-member limit, one-couple-per-user constraint, single-use invitation redemption, one active reunion plan, atomic history append, and read-only member RLS policies.
- WidgetKit extension source, App Group entitlements, and widget snapshot store.
- Widget snapshot writer is explicitly documented to be called only after backend confirmation.

## Current limitations
- The selected date in the screen is only an in-memory local draft. It is not synchronized or persisted.
- Widget has an empty state until a confirmed backend date is written to the App Group.
- Supabase migration has not been applied to a Supabase project.
- Supabase Auth / Realtime client integration is not wired because no Supabase project URL or public anon key has been supplied.
- Native Xcode build, simulator review, and two-device widget testing: NOT RUN.

## Next implementation slice
1. Connect the app to the owner's Supabase project without placing secrets in source control.
2. Add auth and pairing screens / flows.
3. Wire plan mutations to the transactional RPC and update widget snapshot only after server confirmation.
4. Run database integration tests and native Xcode build.

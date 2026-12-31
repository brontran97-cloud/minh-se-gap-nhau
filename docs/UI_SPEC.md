# UI Specification — Romantic Luxury 2026

## Visual direction
A restrained, editorial romantic aesthetic. The app should feel like a premium personal keepsake, not a children's game or a generic social network.

## Design tokens
| Token | Hex | Use |
|---|---|---|
| Warm Ivory | #F6F1E8 | Main canvas |
| Soft Paper | #FDF9F4 | Cards and sheets |
| Deep Burgundy | #581A28 | Primary actions and countdown |
| Dusty Rose | #BB7C7A | Accent and quiet emphasis |
| Charcoal Brown | #2F2826 | Primary text |
| Muted Taupe | #7A6D66 | Secondary text |

## Typography
- Display / emotional headlines: system serif, regular weight.
- UI labels: system rounded or system sans, medium/semibold.
- Countdown numerals: serif with monospaced digits.
- Avoid oversized decorative script fonts and excessive letter spacing.

## Screen 1 — Countdown (primary)
1. Small brand row with subtle heart / sparkle marks.
2. Editorial headline: “Một ngày gần hơn mỗi khi mình nhớ nhau.”
3. Primary countdown card:
   - Label “CÒN LẠI”.
   - Days, hours, minutes, seconds.
   - Reunion date and local time.
4. Primary action: choose or change reunion date.
5. Small quiet footer line.

Empty state:
- “Ngày hẹn của chúng mình”.
- “Chọn ngày hai người sẽ gặp lại.”
- Primary action remains visible.

## Screen 2 — Pairing
- New space: create a shared couple space.
- Invite partner: display one-time QR and short invite code.
- Join space: scan QR or enter code.
- Show explicit waiting / expired / already-used / successful states.
- Never show a partner as paired until the backend confirms redemption.

## Screen 3 — Set reunion
- Date and time picker.
- Timezone label and explanation when the two members' local timezones differ.
- Confirmation summary before save.
- Show “Đang đồng bộ”, “Đã cập nhật”, “Mất kết nối”, and retry states.

## Screen 4 — Change history
- Chronological list.
- Each row shows actor, old date/time, new date/time, and server timestamp.
- History is read-only.

## Widget layouts
- Small: brand label, large timer, reunion date.
- Medium: brand label, timer, date, and a short couple caption.
- Lock Screen rectangular: short timer + date only.
- Use a system timer style for countdown behavior; do not promise continuous widget refresh from app code.

## Interaction and accessibility
- Minimum 44pt hit targets.
- Dynamic Type support; no clipped countdown on accessibility sizes.
- VoiceOver labels for countdown values and actions.
- Sufficient contrast on ivory/paper backgrounds.
- Respect safe areas and system appearance.
- Avoid relying on color alone for sync/error states.

## Current source coverage
The Countdown screen and a first WidgetKit visual foundation exist. Pairing, shared plan editing, history, and backend-driven states remain to be implemented.

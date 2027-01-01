# Two-Account / Two-iPhone Acceptance Matrix

Status: **BLOCKED — physical devices and live provider setup required**
Scope: one real test account per partner, two physical iPhones, current approved TestFlight/debug build.

## Test setup

- Device A: clean app install, account A, unique email/provider identity.
- Device B: clean app install, account B, unique email/provider identity.
- Both devices on independent network connections where practical.
- Use non-production test accounts and disposable test images.
- Capture build SHA, iOS version, device model, backend Worker version and test timestamps.

## Acceptance cases

| ID | Scenario | Action | Expected result | Evidence |
|---|---|---|---|---|
| AUTH-01 | Independent signup | Register A and B with separate identities | Separate user IDs and profiles | D1 rows + screenshots |
| AUTH-02 | Session restore | Force quit/reopen each app | Valid session restored; no cross-account leakage | App logs |
| AUTH-03 | Password reset | Reset A password while A has sessions | Old access and refresh tokens rejected; new login succeeds | API responses + D1 auth_version |
| PAIR-01 | Invite | A creates a single-use invitation | Token expires in configured period and only hash is stored | D1 invitation row |
| PAIR-02 | Redeem | B redeems A’s invitation | Exactly one couple, two active members | D1 rows |
| PAIR-03 | Replay/race | Replay token and attempt concurrent redeem | Replay rejected; at most one redeem succeeds | API trace + D1 |
| PROFILE-01 | Profile isolation | Change A avatar/name | B sees partner’s current shared identity only; no editing of A’s private profile | Screenshots/API |
| MOMENT-01 | Capture | A captures and publishes a Moment | A and B see the same Moment | Two-device capture |
| MOMENT-02 | Offline upload | Disable network during upload, then reconnect | No duplicate Moment; upload either resumes or fails clearly | Logs + D1/R2 |
| MOMENT-03 | Access control | Attempt to fetch a Moment as outsider | 404/denied; R2 key is not directly public | HTTP trace |
| DATE-01 | Reunion date | A updates reunion date with Asia/Ho_Chi_Minh | B receives identical instant and correct local display | Screenshots + D1 |
| DATE-02 | Relationship date | B updates start date/timezone | A receives consistent date/history | Screenshots + D1 |
| REALTIME-01 | Reconnect | Drop network then restore | Client refreshes from canonical server state, no duplicated state | Event/log trace |
| UNLINK-01 | Unlink | A confirms unlink | Shared D1 data and couple R2 prefix are deleted; personal accounts/avatars remain | D1 counts + R2 list |
| UNLINK-02 | Partner state | B is online during unlink | Realtime unlink event clears shared view; B cannot access old couple | Two-device screen recording |
| UNLINK-03 | Re-pair | B later accepts a new invitation | New couple can form only after previous unlink is complete | D1 membership rows |

## Pass criteria

- No account/profile crossover.
- At most one active couple per account and exactly two members per active couple.
- Invitation redemption is one-time and replay-safe.
- No Moment/media exposure to non-members.
- Date instant and timezone display agree across devices.
- Offline/reconnect produces no duplicate or stale shared records.
- Unlink is confirmed only after R2 shared media cleanup completes.
- Personal account and avatar survive unlink.
- No unresolved Critical/High finding from the execution.

## Dependencies

This matrix cannot be completed from Workerd CI alone. It requires:
- two physical iPhones;
- Apple capability/credentials if Apple Sign In is tested;
- Google OAuth owner credentials if Google Sign In is tested;
- verified email sender/domain if email registration/reset is tested;
- an approved deployed test backend or a disposable hosted environment.

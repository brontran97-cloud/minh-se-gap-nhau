# 100x Engineering Decisions — Mình Sẽ Gặp Nhau

Last updated: 2027-01-01
Repository: `brontran97-cloud/minh-se-gap-nhau`
Active branch: `feature/cloudflare-backend`
PR #2 remains Draft and unmerged.

## Accepted architectural decisions

### ADR-D01 — Cloudflare is the only intended backend
Use Workers for HTTP/business logic, D1 for relational metadata and authorization state, R2 for private binary media, and a couple-scoped Durable Object for realtime and media-operation serialization. Supabase is not used by this branch.

### ADR-D02 — D1 is the canonical source of truth
Moment visibility and private media access are decided by current D1 metadata plus active membership. R2 object existence alone never grants a client access. A deleted Moment must return 404 even while an R2 cleanup retry is pending.

### ADR-D03 — Couple-scoped media lifecycle is serialized
Moment create/delete, unlink close and upload-intent recovery are routed through the couple's Durable Object. Uploads write a durable intent before R2; deletion uses a D1 outbox with unique object-key idempotency, lease recovery and bounded exponential backoff.

### ADR-D04 — Membership constraints are enforced in D1
One active couple per user is protected by a unique partial index. A couple is limited to two active members both on INSERT and reactivation UPDATE. Application validation is not the only enforcement layer.

### ADR-D05 — Password storage is versioned and backward-compatible
New password hashes use PBKDF2-HMAC-SHA256, 600,000 iterations, 16-byte random salt and 32-byte derived key. Existing 120,000 iteration hashes remain verifiable and upgrade after successful authentication. Unknown-account login performs a fixed-cost dummy derivation to reduce timing enumeration.

### ADR-D06 — Password credential changes invalidate access and refresh tokens
D1 `users.auth_version` is embedded in access JWTs and compared on every authenticated request. D1 `sessions.auth_version` binds refresh tokens to the same version. Password reset/change increments the user version and revokes active sessions; refresh rotation must match the current account version and use a conditional insert, preventing stale refresh races.

### ADR-D07 — Auth anti-abuse controls fail closed
Cloudflare Rate Limiting bindings enforce route/IP and hashed-identity limits. If the limiter is unavailable, auth requests fail closed with 503. The limits are approximate/location-scoped, not a strict global counter; broader public onboarding still requires WAF/bot controls and monitoring.

### ADR-D08 — Release source stays isolated from production until explicit approval
Do not apply remote D1 migrations 0003–0006 or deploy the latest Worker until the latest CI passes, hosted acceptance is complete, a rollback plan is recorded and the owner explicitly approves the production release. Keep PR #2 Draft; do not merge or alter main.

### ADR-D09 — Privacy cleanup is not declared complete until storage confirms it
Unlink completion requires R2 prefix deletion confirmation. A pending cleanup job returns an incomplete/pending response; the UI must not claim complete deletion prematurely. Personal account and avatar objects must not be swept with couple-scoped media.

## Product constraints retained

- Exactly two partners per couple.
- Independent user identity, display name and personal avatar.
- Camera-first Moments is preserved.
- Free non-profit MVP; no Premium/paywall/ads/subscriptions.
- English code and technical docs; Vietnamese UI strings.
- Preserve local-only mode when the backend is not configured.

## Decisions requiring owner input

- Supply Google OAuth Client ID/Secret through the secret manager, not source control.
- Complete Apple Developer capability and live Apple Sign In verification.
- Choose/configure a verified transactional email sender/domain.
- Provide two physical iPhones or equivalent owner-operated acceptance access.
- Approve production migration/deployment as a separate release action after verification.

# Security Review — Mình Sẽ Gặp Nhau

Review date: 2027-01-01
Repository: `brontran97-cloud/minh-se-gap-nhau`
Branch: `feature/cloudflare-backend`
PR: #2 (Draft, not merged)
Review type: **SELF-REVIEW ONLY** — source and CI evidence, not an independent penetration test.
Status: **PARTIAL / NOT READY FOR PRODUCTION**

## Scope and evidence

Reviewed Worker authentication and authorization, OIDC validation, password handling, D1 membership constraints, private R2 media access, rate-limit configuration, Durable Object media lifecycle and the iOS auth client. CI #434 (run ID 53095175758, commit c29b320...) passed both Cloudflare verification and iOS build/test. Cloudflare Workerd passed 5 files / 16 tests; iOS XCTest passed 40 tests with 0 failures. This review is not an independent penetration test.

A successful type-check/build/test does not prove deployed configuration, provider credentials, physical-device behavior or resistance to a real attacker. No production D1 migration or Worker deployment was performed in this review.

## Findings

| ID | Severity before fix | Finding | Source remediation | Evidence / status |
|---|---|---|---|---|
| SEC-01 | High | Deleted Moment media could still be fetched while R2 cleanup was pending because authorization checked couple membership but not active D1 Moment metadata. | Media reads now require an exact, non-deleted Moment row and active membership; profile avatar reads require the current D1 avatar key and self/active-partner relationship. | Workerd integration coverage added; passed in CI #350/#375 prior to the latest auth-version additions. Re-run in #376. |
| SEC-02 | High | Public auth endpoints lacked explicit rate limits. | Added 30 requests/minute per IP and route plus 5 requests/minute per hashed identity for registration, login and password-reset requests. Fails closed with 503 if the limiter is unavailable. | Wrangler dry-run and Cloudflare CI passed in #350/#375. Live production binding is not deployed/read-back verified. Cloudflare counters are approximate and location-scoped, not a strict global quota. |
| SEC-03 | High | PBKDF2-SHA256 used 120,000 iterations. | New hashes use 600,000 iterations; legacy 120,000 hashes remain verifiable and are upgraded after successful login. Unknown-account login performs a fixed current-cost dummy KDF to reduce timing-based enumeration. | Unit tests cover new hashes, legacy compatibility, malformed hashes and dummy hash. OWASP PBKDF2 guidance is documented in references below. Latest CI #376 pending. |
| SEC-04 | Medium | Registration response revealed whether an email already existed. | Duplicate registration now returns the same generic accepted response; iOS copy is non-enumerating. | Source change and iOS build in CI #350; revalidate current snapshot. |
| SEC-05 | Medium | A direct Google ID-token login path did not bind the token to a one-time nonce. | Removed the unused direct-token route; the app uses Authorization Code + PKCE, state, stored nonce and one-time exchange code. | Source change; latest Wrangler build pending CI #376. |
| SEC-06 | Medium | Identity-token validation did not require all temporal/identity claims. | Enforces provider algorithm/key ID/issuer, subject, audience/authorized party, issued-at, expiry and not-before; JWKS and Google code exchange have bounded 5-second network timeouts. Apple and Google flows verify the stored nonce. | Source and CI verification in earlier run #350; real Apple/Google provider tests remain blocked by credentials/capabilities. |
| SEC-07 | Medium | Password changes revoked refresh sessions but did not invalidate stateless access JWTs immediately. | Added `users.auth_version` and `sessions.auth_version`; access JWTs carry the account version, authenticated requests compare against D1, and refresh-token consumption plus next-session insertion are fenced by the current account version. Password reset/change increments the version and revokes active refresh sessions. | Migrations 0004–0005 and Workerd test for stale access/refresh-token rejection are in source. Cloudflare verification passed in #395. Remote D1 columns are absent; production is not migrated. |
| SEC-13 | Medium | Refresh rotation could race with password reset and create a new refresh session after bulk session revocation. | Session rows now carry the account auth_version; refresh consumes only a session whose version still matches the user row, and inserts the next session using `INSERT ... SELECT` with the same version predicate. | Migration 0005 and stale-refresh integration coverage are in source; Cloudflare verification passed in #395. Remote D1 does not yet contain sessions.auth_version. |
| SEC-08 | Medium | Email verification/reset token selection and consumption were separate operations, permitting a race on concurrent redemption. | Token consumption uses conditional `UPDATE ... RETURNING` to claim a valid unused token once. | Source change and previous Cloudflare CI pass; concurrency acceptance still needed. |
| SEC-09 | Medium | Logout cannot revoke an already issued stateless access token immediately. | Access JWT lifetime remains 15 minutes; refresh token is revoked on logout. Password change/reset is additionally protected by auth_version. | Accepted residual limitation for this MVP; an access token stolen before logout can remain usable until its short expiry. A per-session token ID/denylist could remove this window later. |
| SEC-10 | Medium | Rate limits are not a global, exact anti-abuse counter. | Cloudflare Rate Limiting bindings are configured by route/IP and identity hash. | Residual platform limitation: Cloudflare rate-limit counters are approximate and evaluated at locations. Add edge WAF/bot controls and monitoring before broad public onboarding. |
| SEC-11 | Medium | Replacing or removing a profile avatar could leave an orphan R2 object when deletion failed. | Migration 0007 adds an owner-scoped `profile_media_cleanup_jobs` outbox. Avatar replacement/removal commits the cleanup job and canonical `avatar_key` update in one D1 batch; the worker checks the current D1 pointer before deleting, uses leases/backoff, and retries via Cron/manual cleanup. Repeated delete requests do not claim completion while jobs remain pending. | Six Workerd tests cover replacement, deletion, R2 failure/retry, current-avatar protection/requeue, concurrent uploads and repeated deletion while cleanup is pending. CI #469 passed 25 Workerd tests. Hosted R2 failure injection remains NOT RUN; migration 0007 is not deployed. |
| SEC-12 | High release gate | Live provider, two-device and production unlink/media behavior have not been independently accepted. | Automated tests cover source-level D1/R2/DO paths; live provider and two-device acceptance remain a separate release gate. | NOT VERIFIED. Requires provider credentials/capabilities, verified email sender and two physical iPhones. |

## Controls now in source

- JWT: HS256/JWT header, issuer, audience, UUID subject, email, issued-at, expiry and maximum access-token lifetime.
- Identity providers: fixed allowed algorithms, issuer/audience/azp/temporal checks, JWKS lookup timeout and state/nonce/PKCE for Google.
- Passwords: PBKDF2-SHA256 600,000 iterations for new hashes, salted 16-byte random salt, 32-byte derived key, legacy upgrade path and unknown-account dummy derivation.
- Auth abuse controls: per-route/IP and per-identity limiters; fail closed on limiter errors.
- One-time email/OAuth artifacts: conditional atomic consumption.
- Private media: D1 metadata authorization, active membership, exact media key binding and 404 for unauthorized resources.
- Password reset/change: refresh-session revocation plus account auth_version invalidation of outstanding access JWTs.
- Membership: D1 unique partial index for one active couple/account and trigger limiting a couple to two members.

## Verification still required

1. CI #469 is green for application-source commit becd514: 8 Workerd files / 25 tests and 40 iOS XCTest passed; CI #472 revalidated current PR head 9e28252 with both CI jobs green. Preserve CI as a gate on subsequent source changes.
2. Test Cloudflare Rate Limiting behavior after an approved deployment and confirm namespaces/bindings/read-back. Do not assume the per-location approximate counter is a global quota.
3. Run R2 deletion failure injection and confirm durable retry after a Worker/DO interruption.
4. Run concurrent invite redemption and upload/unlink against a disposable hosted environment.
5. Verify Apple Sign In with the production App ID capability and a live identity token.
6. Verify Google OAuth callback, PKCE, nonce and one-time code exchange with owner-supplied credentials.
7. Verify email verification/reset with a verified sender and real mailboxes.
8. Run two separate accounts on two physical iPhones, including stale session, logout, password change and unlink.
9. Configure monitoring, alarms and Cloudflare WAF/bot controls before public onboarding.

## References

- OWASP Password Storage Cheat Sheet: PBKDF2-HMAC-SHA256 guidance (600,000 iterations) and Argon2id recommendation: https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html
- Cloudflare Rate Limiting API / Worker binding: https://developers.cloudflare.com/workers/runtime-apis/bindings/rate-limit/
- Cloudflare Wrangler configuration: https://developers.cloudflare.com/workers/wrangler/configuration/

## Production D1 schema and data read-back — 2027-01-01

The production database was queried read-only after the latest source migrations were added:
- 16 existing tables were returned; `media_cleanup_jobs` is absent.
- `users` has no `auth_version` column.
- `sessions` has no `auth_version` column.
- The only `couple_members_*` trigger is `couple_members_max_two` on INSERT; the reactivation UPDATE trigger is absent.
- Counts for users, couples, couple_members, moments, invitations and audit_events are all zero.

Therefore migrations 0003, 0004, 0005, 0006 and 0007 remain source-only and have NOT been applied to production D1. The current deployed Worker is not the latest branch build. These are intentional deployment blockers, not missing code.

## Release verdict

**NOT READY FOR PRODUCTION.** Source-level risk reduction is meaningful and current application-source CI #469 is green, but deployed binding verification, live provider tests, hosted failure injection, two-device acceptance and independent security review remain release gates. This document is a self-review, not an independent security audit.

# Shared-space unlink and cleanup

## Irreversible unlink contract

Unlinking permanently deletes the shared couple space. It does not delete either person's authentication account, personal profile or personal avatar.

The authenticated Worker resolves the caller's active couple from D1. It never trusts a client-supplied couple ID.

## Atomic database cleanup

The Worker executes one D1 batch that:

1. Inserts a cleanup job owned by the requesting account.
2. Deletes pending invitations.
3. Deletes Moments metadata.
4. Deletes reunion plan and reunion history.
5. Deletes relationship profile and relationship history.
6. Deletes couple-scoped audit events.
7. Deletes both active memberships.
8. Deletes the couple row.

The cleanup job intentionally has no foreign key to the couple row, so it remains available after the shared data is deleted.

## Private R2 cleanup

Moments are stored under moments/<couple-id>/<moment-id>. The Worker lists and deletes every object under the former couple prefix, including objects left behind by interrupted uploads.

- Deletion is idempotent; already-removed objects do not block retries.
- The Worker processes object pages and records the attempt count.
- On failure, the job returns to pending with a bounded error message.
- On success, the job becomes completed.
- The unlink endpoint returns cleanup_complete: true only after R2 confirms deletion. Otherwise it returns HTTP 202 and a cleanup job ID.
- A five-minute Cron Trigger retries pending jobs if the app closes.
- An authenticated former member can call /v1/cleanup/retry to reconcile jobs requested by their account.

Once membership rows are removed, both former partners immediately lose access to the old couple data and media, even while R2 deletion is pending.

## Concurrency and access control

- The partial unique index permits one active couple per user.
- A D1 trigger rejects more than two active members per couple.
- Every couple-scoped read/write derives membership server-side.
- Media reads check active membership against the couple prefix.
- Profile avatar reads are restricted to the owning account.
- The cleanup job is scoped to the requesting account for client retries.
- Realtime WebSocket access is validated before the Durable Object connection is opened.

## Recovery and verification

The current implementation must be tested against the deployed Worker and D1/R2 resources for:

- both former partners losing access immediately after unlink;
- all shared D1 rows being removed;
- all couple-scoped R2 objects being removed;
- personal profiles and avatars remaining intact;
- a simulated R2 deletion failure leaving a retryable job;
- a later retry completing a partially deleted prefix;
- a worker interruption being recovered by the Cron Trigger;
- concurrent pairing and unlink requests respecting the one-couple/two-member constraints.

## Deployment status

D1 migrations 0001 and 0002 have been applied to the project database. The Worker, JWT secret and five-minute cleanup schedule have been created. The Worker runtime endpoint and end-to-end unlink behavior still require live verification. Apple provider audience is configured to the app bundle ID; Google OAuth credentials and an outbound email sender are not yet configured.

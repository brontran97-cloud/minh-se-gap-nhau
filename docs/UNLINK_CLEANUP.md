# Shared-space unlink and cleanup

## Data lifecycle

Unlinking is an irreversible operation. The authenticated `end_couple()` RPC runs in one database transaction:

1. Resolve the caller's active couple and lock its row.
2. Re-check active membership after the lock is acquired.
3. Capture every object key under `couple-moments/<couple-id>/<user-id>/`, including uploaded media that has no published Moments row.
4. Insert a cleanup job owned by the account that requested unlink.
5. Deactivate both memberships.
6. Delete shared Moments metadata, reunion plan and history, relationship profile and history, and invitations.
7. Delete the `couples` row. Its `ON DELETE CASCADE` removes the membership rows.
8. Return the cleanup-job ID.

The two accounts, their authentication identities, personal profiles and profile avatars are retained. No profile-avatar object is included in the cleanup job. The cleanup-job receipt is operational metadata; after successful removal it retains only the job ID, requesting user ID, completed status and timestamps. Its couple ID and Storage paths are cleared.

## Upload / unlink concurrency

The Storage upload policy and a `BEFORE INSERT OR UPDATE` trigger both call `can_upload_couple_moment()`. That function takes a `FOR KEY SHARE` lock on the owning couple row and validates the authenticated owner is still an active member. The trigger runs in the transaction that writes the final `storage.objects` row, so the lock is held through that metadata commit. `end_couple()` takes `FOR UPDATE` on the same row.

This serializes the final object write against unlink: an object insert that commits first is included when unlink enumerates the private bucket; if unlink wins the lock, the couple is removed and the object write is rejected. This covers the gap between an earlier upload-policy check and the final Storage metadata write. Shared database writers in migration 005 use the same couple-row lock and re-check membership after acquiring it.

## Storage cleanup worker

The Edge Function is `process-couple-cleanup`:

- A signed-in user can process only cleanup jobs whose `requested_by` equals their authenticated user ID.
- A trusted scheduled caller can use the project's secret API key to process the oldest pending job globally.
- The worker lists each couple/user folder and removes only the object paths captured by the unlink transaction.
- It removes objects in batches of 100. Already-removed objects are skipped, so a partial failure can be retried safely.
- On success, the job is marked completed and the couple ID and object paths are cleared.
- On failure, the job returns to pending. A worker crash can be recovered after its five-minute lease expires.
- Replaying a completed job ID returns a completed receipt. A missing exact job ID is not treated as success.

The iOS repository persists all pending job IDs under the authenticated account's local key and reconciles them with the server on app launch or retry. If the unlink RPC committed but its response was lost, the app discovers the server-side pending job by the current account rather than assuming the unlink failed.

## Supabase CLI layout

The canonical Supabase project is in `backend/supabase/`:

```text
backend/supabase/
  config.toml
  migrations/
    20261231000100_initial_mvp.sql
    20261231000200_relationship_and_moments.sql
    20261231000300_profiles.sql
    20261231000400_pairing_lifecycle.sql
    20261231000500_active_membership_authorization.sql
    20261231000600_atomic_unlink_cleanup.sql
  functions/
    process-couple-cleanup/
      index.ts
```

The function uses `@supabase/server` with both `user` and `secret` authentication modes. The config sets `verify_jwt = false` because the function also accepts a secret API key; the `withSupabase` wrapper performs the actual credential validation. User calls are still validated against the Supabase Auth JWT. Supabase's `user` auth mode requires asymmetric JWT signing keys; verify the selected project's Auth signing-key configuration before enabling the function. Secret keys must never be stored in the iOS app or committed to Git.

After the owner provisions and approves a project, use the explicit project reference for every hosted mutation:

```bash
supabase --workdir backend link --project-ref <project-ref>
supabase --workdir backend db push --remote=<project-ref> --yes
supabase --workdir backend functions deploy process-couple-cleanup --remote=<project-ref> --yes
```

Do not run these commands against an unverified target. The local CI job uses a disposable local Supabase stack and does not deploy to a hosted project.

## Scheduled recovery

The app normally invokes the worker immediately after unlink. A scheduled worker is also required for the edge case where the app closes after the database transaction commits but before it can resume cleanup.

After the project is provisioned, enable the required Supabase Cron, Vault and Net extensions, store the project's secret API key in Vault, and schedule a POST to:

`https://<project-ref>.supabase.co/functions/v1/process-couple-cleanup`

Send the secret key in the `apikey` header and an empty JSON body. Do not put the key directly in SQL, a migration, GitHub source, or the iOS app. The Edge Function's secret-auth mode validates that key. Each scheduled call claims at most one job; a one-minute schedule gradually drains the queue without unbounded execution.

## Verification requirements

The repository CI checks the Edge Function with Deno and starts a disposable local Supabase stack to apply all six migrations. Hosted acceptance testing is still required to prove:

- both former partners lose access to the old couple's database rows and Storage objects;
- personal profiles and profile avatars remain intact;
- a Storage failure leaves a retryable job;
- retry after partial deletion skips objects already removed;
- an interrupted worker is reclaimed after the lease expires;
- simultaneous Storage upload and unlink cannot leave a new orphan object;
- two separate users cannot claim or inspect each other's cleanup jobs.

## Current deployment state

The migration and Edge Function are source-controlled only. The connected Supabase account currently returns no projects, so no hosted database migration, Edge Function deployment, cron schedule or two-account integration test has been performed. The unlink feature must not be described as production-active until those hosted checks pass.

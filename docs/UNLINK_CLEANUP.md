# Shared-space unlink and cleanup

## Behavior

The authenticated `end_couple()` RPC performs the database portion in one transaction:

1. Locks the couple row used by shared-data writers.
2. Re-checks that the caller is still an active member.
3. Captures every object key under `couple-moments/<couple-id>/`, including uploads without a published Moments row.
4. Enqueues a cleanup job.
5. Deactivates both memberships and expires pending invitations.
6. Deletes Moments metadata, reunion plan and history, relationship profile and history, and invitations.
7. Retains each account, its personal profile and its profile avatar. The historical couple and inactive membership rows remain.

The shared space becomes inaccessible as soon as the transaction commits. Storage objects are then removed by `process-couple-cleanup`. The worker processes objects in batches of 100. A failed removal leaves the job pending with its error; an abandoned processing lease can be reclaimed after five minutes. A completed job clears its stored object keys.

## Deployment order

1. Apply migrations `202612310001` through `202612310006` in order to an owner-approved Supabase project.
2. Deploy the Edge Function:
   `supabase functions deploy process-couple-cleanup`.
3. Ensure the function has the standard `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` environment variables. Never put the service-role key in the iOS app.
4. The iOS client invokes the function after the unlink RPC using its authenticated session. A failed invocation does not reverse unlink; the job remains retryable and the UI exposes a retry action.
5. For recovery when a client closes before invoking the worker, configure a trusted scheduled caller to POST to the function periodically with a dedicated `CLEANUP_WORKER_SECRET` bearer token. Store that secret only in Supabase function secrets / the scheduler. The function can also be invoked by an authenticated app session.

## Security and acceptance checks

- Anonymous and authenticated clients cannot read or mutate cleanup jobs.
- Only the service-role worker RPCs can claim, complete or fail jobs.
- A non-authenticated request to the Edge Function is rejected unless it has the separately configured worker secret.
- A former member cannot access the shared rows or media after the unlink transaction.
- The worker only deletes keys captured from the private `couple-moments` bucket for a couple whose unlink transaction already committed.
- A cleanup error leaves the job retryable; a successful cleanup clears the keys and marks the job completed.
- Accounts and personal profile/avatar data are not deleted.

## Current limitation

Migration and Edge Function are source artifacts only. No Supabase project is configured in this repository, so SQL execution, Storage deletion, Edge Function deployment, retry behavior and two-account end-to-end verification remain untested. Do not describe remote deletion as production-verified until those checks pass.

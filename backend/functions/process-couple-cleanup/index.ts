import { withSupabase } from "npm:@supabase/server@1";

interface CleanupRequest {
  job_id?: string;
}

interface CleanupJob {
  job_id: string;
  couple_id: string;
  storage_keys: string[];
  attempt_count: number;
  already_completed: boolean;
}

Deno.serve(
  withSupabase({ auth: ["user", "secret"] }, async (request, context) => {
    if (request.method !== "POST") {
      return jsonResponse({ completed: false, error: "method_not_allowed" }, 405);
    }

    let body: CleanupRequest = {};
    try {
      body = await request.json() as CleanupRequest;
    } catch {
      body = {};
    }

    const requestedJobID = body.job_id?.trim();
    if (requestedJobID && !isUUID(requestedJobID)) {
      return jsonResponse({ completed: false, error: "invalid_job_id" }, 400);
    }

    // A user JWT can only claim cleanup jobs created by that same account.
    // A project secret is reserved for trusted scheduled workers and can
    // process any pending job.
    const requestingUserID = context.authMode === "user"
      ? context.userClaims?.id
      : null;

    if (context.authMode === "user" && !requestingUserID) {
      return jsonResponse({ completed: false, error: "user_identity_missing" }, 401);
    }

    const { data: jobs, error: claimError } = await context.supabaseAdmin.rpc(
      "claim_couple_cleanup_job",
      {
        p_requesting_user_id: requestingUserID,
        p_job_id: requestedJobID ?? null,
      },
    );

    if (claimError) {
      console.error("cleanup_claim_failed", claimError.code);
      return jsonResponse({ completed: false, retryable: true }, 500);
    }

    const job = (jobs as CleanupJob[] | null)?.[0];
    if (!job) {
      // Do not treat a missing exact job as success. This also detects a
      // client/server migration mismatch instead of falsely reporting deletion.
      return jsonResponse({
        completed: false,
        retryable: true,
        reason: "job_not_claimed",
      }, 409);
    }

    if (job.already_completed) {
      return jsonResponse({ completed: true, already_completed: true }, 200);
    }

    const keys = Array.isArray(job.storage_keys)
      ? job.storage_keys.filter((key): key is string =>
        typeof key === "string" && key.length > 0
      )
      : [];

    try {
      for (let offset = 0; offset < keys.length; offset += 100) {
        const { error } = await context.supabaseAdmin.storage
          .from("couple-moments")
          .remove(keys.slice(offset, offset + 100));

        if (error) {
          throw new Error("storage_remove_failed");
        }
      }

      const { error: completeError } = await context.supabaseAdmin.rpc(
        "complete_couple_cleanup_job",
        { p_job_id: job.job_id },
      );

      if (completeError) {
        throw new Error("cleanup_completion_failed");
      }

      return jsonResponse({
        completed: true,
        removed_object_count: keys.length,
      }, 200);
    } catch (error) {
      const safeErrorCode = error instanceof Error
        ? error.message
        : "cleanup_failed";

      const { error: retryError } = await context.supabaseAdmin.rpc(
        "fail_couple_cleanup_job",
        { p_job_id: job.job_id },
      );

      if (retryError) {
        console.error("cleanup_retry_mark_failed", retryError.code);
      }

      console.error("cleanup_failed", safeErrorCode);
      return jsonResponse({ completed: false, retryable: true }, 500);
    }
  }),
);

function isUUID(value: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
    .test(value);
}

function jsonResponse(body: Record<string, unknown>, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

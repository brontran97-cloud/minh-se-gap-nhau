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

interface StorageListItem {
  name: string;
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

    // User JWTs are restricted to jobs created by that account. A project
    // secret is reserved for trusted scheduled workers processing the queue.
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
      if (requestedJobID) {
        return jsonResponse({
          completed: false,
          retryable: true,
          reason: "job_not_claimed",
        }, 409);
      }

      return jsonResponse({
        completed: true,
        no_pending_jobs: true,
        removed_object_count: 0,
      }, 200);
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
      // Storage remove can be retried after a partial failure. List each
      // owning folder first, so already-removed objects are skipped rather
      // than turning an otherwise successful retry into a 404.
      const expectedByFolder = new Map<string, Set<string>>();
      for (const key of keys) {
        const parts = key.split("/");
        if (parts.length !== 3 || parts.some((part) => part.length === 0)) {
          throw new Error("invalid_storage_key");
        }

        const folder = parts.slice(0, 2).join("/");
        const expectedNames = expectedByFolder.get(folder) ?? new Set<string>();
        expectedNames.add(parts[2]);
        expectedByFolder.set(folder, expectedNames);
      }

      const existingKeys: string[] = [];
      for (const [folder, expectedNames] of expectedByFolder) {
        let offset = 0;

        while (true) {
          const { data, error } = await context.supabaseAdmin.storage
            .from("couple-moments")
            .list(folder, { limit: 1000, offset });

          if (error) {
            throw new Error("storage_list_failed");
          }

          const page = (data ?? []) as StorageListItem[];
          for (const item of page) {
            if (expectedNames.has(item.name)) {
              existingKeys.push(`${folder}/${item.name}`);
            }
          }

          if (page.length < 1000) break;
          offset += page.length;
        }
      }

      // Storage supports up to 1000 paths per remove request; use smaller
      // batches to keep request payloads bounded.
      for (let offset = 0; offset < existingKeys.length; offset += 100) {
        const { error } = await context.supabaseAdmin.storage
          .from("couple-moments")
          .remove(existingKeys.slice(offset, offset + 100));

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
        removed_object_count: existingKeys.length,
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

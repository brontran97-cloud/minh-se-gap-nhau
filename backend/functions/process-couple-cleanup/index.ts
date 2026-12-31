import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse({ error: "method_not_allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({ error: "worker_configuration_missing" }, 500);
  }

  const authorization = request.headers.get("Authorization") ?? "";
  const workerSecret = Deno.env.get("CLEANUP_WORKER_SECRET");
  const isWorkerRequest = Boolean(workerSecret) &&
    authorization === `Bearer ${workerSecret}`;

  const supabase = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  if (!isWorkerRequest) {
    const accessToken = authorization.startsWith("Bearer ")
      ? authorization.slice("Bearer ".length)
      : "";
    if (!accessToken) return jsonResponse({ error: "unauthorized" }, 401);

    const { data: userData, error: authError } = await supabase.auth.getUser(accessToken);
    if (authError || !userData.user) {
      return jsonResponse({ error: "unauthorized" }, 401);
    }
  }

  const { data: jobs, error: claimError } = await supabase.rpc(
    "claim_couple_cleanup_job",
  );
  if (claimError) {
    return jsonResponse({ error: "cleanup_claim_failed" }, 500);
  }

  const job = jobs?.[0];
  if (!job) {
    return jsonResponse({ processed: false, reason: "no_pending_jobs" }, 200);
  }

  const keys = Array.isArray(job.storage_keys)
    ? job.storage_keys.filter((key: unknown): key is string =>
      typeof key === "string" && key.length > 0
    )
    : [];

  try {
    // Storage removal is idempotent for already-absent objects.
    for (let offset = 0; offset < keys.length; offset += 100) {
      const { error } = await supabase.storage
        .from("couple-moments")
        .remove(keys.slice(offset, offset + 100));
      if (error) throw new Error(error.message);
    }

    const { error: completeError } = await supabase.rpc(
      "complete_couple_cleanup_job",
      { p_job_id: job.job_id },
    );
    if (completeError) throw new Error(completeError.message);

    return jsonResponse({
      processed: true,
      job_id: job.job_id,
      removed_object_count: keys.length,
    }, 200);
  } catch (error) {
    const message = error instanceof Error ? error.message : "unknown_error";
    await supabase.rpc("fail_couple_cleanup_job", {
      p_job_id: job.job_id,
      p_error: message,
    });
    return jsonResponse({
      processed: true,
      job_id: job.job_id,
      cleanup_pending_retry: true,
    }, 500);
  }
});

function jsonResponse(body: Record<string, unknown>, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

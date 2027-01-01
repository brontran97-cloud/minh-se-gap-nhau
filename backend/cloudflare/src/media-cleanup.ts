import { cleanupLeaseUntil, cleanupRetryAt } from "./cleanup-policy";

export interface MediaCleanupEnvironment {
  DB: D1Database;
  MEDIA: R2Bucket;
}

export async function enqueueMediaCleanup(env: MediaCleanupEnvironment, objectKey: string, coupleId: string, requestedBy: string): Promise<string> {
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  await env.DB.prepare(
    "INSERT INTO media_cleanup_jobs (id,couple_id,object_key,requested_by,status,created_at,updated_at) VALUES (?,?,?,?,'pending',?,?) ON CONFLICT(object_key) DO NOTHING"
  ).bind(id, coupleId, objectKey, requestedBy, now, now).run();
  const existing = await env.DB.prepare("SELECT id FROM media_cleanup_jobs WHERE object_key=?")
    .bind(objectKey).first<{ id: string }>();
  if (!existing) throw new Error("media_cleanup_job_persist_failed");
  return existing.id;
}

export async function processMediaCleanupJob(env: MediaCleanupEnvironment, jobId: string): Promise<boolean> {
  const now = new Date().toISOString();
  const leaseUntil = cleanupLeaseUntil();
  const job = await env.DB.prepare(
    "UPDATE media_cleanup_jobs SET status='processing',attempts=attempts+1,updated_at=?,lease_until=? WHERE id=? AND (status='pending' OR (status='processing' AND lease_until<?)) AND (next_attempt_at IS NULL OR next_attempt_at<=?) RETURNING object_key,attempts"
  ).bind(now, leaseUntil, jobId, now, now).first<{ object_key: string; attempts: number }>();
  if (!job) {
    const existing = await env.DB.prepare("SELECT status FROM media_cleanup_jobs WHERE id=?").bind(jobId).first<{ status: string }>();
    return existing?.status === "completed";
  }
  try {
    await env.MEDIA.delete(job.object_key);
    const completedAt = new Date().toISOString();
    await env.DB.prepare(
      "UPDATE media_cleanup_jobs SET status='completed',completed_at=?,updated_at=?,lease_until=NULL,last_error=NULL WHERE id=?"
    ).bind(completedAt, completedAt, jobId).run();
    return true;
  } catch (error) {
    const retryAt = cleanupRetryAt(job.attempts);
    await env.DB.prepare(
      "UPDATE media_cleanup_jobs SET status='pending',updated_at=?,lease_until=NULL,next_attempt_at=?,last_error=? WHERE id=?"
    ).bind(new Date().toISOString(), retryAt, String(error).slice(0, 500), jobId).run();
    return false;
  }
}

export async function enqueueProfileMediaCleanup(env: MediaCleanupEnvironment, objectKey: string, ownerUserId: string): Promise<string> {
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  await env.DB.prepare(
    "INSERT INTO profile_media_cleanup_jobs (id,owner_user_id,object_key,status,created_at,updated_at) VALUES (?,?,?,'pending',?,?) ON CONFLICT(object_key) DO UPDATE SET owner_user_id=excluded.owner_user_id,status='pending',attempts=0,created_at=excluded.created_at,updated_at=excluded.updated_at,next_attempt_at=NULL,lease_until=NULL,completed_at=NULL,last_error=NULL WHERE profile_media_cleanup_jobs.status='completed' AND profile_media_cleanup_jobs.last_error='object_still_referenced'"
  ).bind(id, ownerUserId, objectKey, now, now).run();
  const existing = await env.DB.prepare("SELECT id FROM profile_media_cleanup_jobs WHERE object_key=?")
    .bind(objectKey).first<{ id: string }>();
  if (!existing) throw new Error("profile_media_cleanup_job_persist_failed");
  return existing.id;
}

export async function processProfileMediaCleanupJob(env: MediaCleanupEnvironment, jobId: string): Promise<boolean> {
  const now = new Date().toISOString();
  const leaseUntil = cleanupLeaseUntil();
  const job = await env.DB.prepare(
    "UPDATE profile_media_cleanup_jobs SET status='processing',attempts=attempts+1,updated_at=?,lease_until=? WHERE id=? AND (status='pending' OR (status='processing' AND lease_until<?)) AND (next_attempt_at IS NULL OR next_attempt_at<=?) RETURNING owner_user_id,object_key,attempts"
  ).bind(now, leaseUntil, jobId, now, now).first<{ owner_user_id: string; object_key: string; attempts: number }>();
  if (!job) {
    const existing = await env.DB.prepare("SELECT status FROM profile_media_cleanup_jobs WHERE id=?").bind(jobId).first<{ status: string }>();
    return existing?.status === "completed";
  }

  // Retain the object only if D1 still points to it at the exact update.
  // This conditional write closes the race with a concurrent avatar replacement.
  const retainedAt = new Date().toISOString();
  const retained = await env.DB.prepare(
    "UPDATE profile_media_cleanup_jobs SET status='completed',completed_at=?,updated_at=?,lease_until=NULL,last_error='object_still_referenced' WHERE id=? AND EXISTS (SELECT 1 FROM profiles WHERE user_id=? AND avatar_key=?)"
  ).bind(retainedAt, retainedAt, jobId, job.owner_user_id, job.object_key).run();
  if (Number(retained.meta.changes ?? 0) === 1) return true;

  try {
    await env.MEDIA.delete(job.object_key);
    const completedAt = new Date().toISOString();
    await env.DB.prepare(
      "UPDATE profile_media_cleanup_jobs SET status='completed',completed_at=?,updated_at=?,lease_until=NULL,last_error=NULL WHERE id=?"
    ).bind(completedAt, completedAt, jobId).run();
    return true;
  } catch (error) {
    const retryAt = cleanupRetryAt(job.attempts);
    await env.DB.prepare(
      "UPDATE profile_media_cleanup_jobs SET status='pending',updated_at=?,lease_until=NULL,next_attempt_at=?,last_error=? WHERE id=?"
    ).bind(new Date().toISOString(), retryAt, String(error).slice(0, 500), jobId).run();
    return false;
  }
}

export async function processProfileMediaCleanupJobs(env: MediaCleanupEnvironment, limit: number, ownerUserId?: string): Promise<boolean> {
  const now = new Date().toISOString();
  const jobs = ownerUserId
    ? await env.DB.prepare(
      "SELECT id FROM profile_media_cleanup_jobs WHERE owner_user_id=? AND status<>'completed' AND (next_attempt_at IS NULL OR next_attempt_at<=?) ORDER BY updated_at LIMIT ?"
    ).bind(ownerUserId, now, limit).all<{ id: string }>()
    : await env.DB.prepare(
      "SELECT id FROM profile_media_cleanup_jobs WHERE status<>'completed' AND (next_attempt_at IS NULL OR next_attempt_at<=?) ORDER BY updated_at LIMIT ?"
    ).bind(now, limit).all<{ id: string }>();
  let processingComplete = true;
  for (const job of jobs.results ?? []) {
    processingComplete = (await processProfileMediaCleanupJob(env, job.id)) && processingComplete;
  }

  const outstanding = ownerUserId
    ? await env.DB.prepare(
      "SELECT COUNT(*) AS count FROM profile_media_cleanup_jobs WHERE owner_user_id=? AND status<>'completed'"
    ).bind(ownerUserId).first<{ count: number }>()
    : await env.DB.prepare(
      "SELECT COUNT(*) AS count FROM profile_media_cleanup_jobs WHERE status<>'completed'"
    ).first<{ count: number }>();

  return processingComplete && Number(outstanding?.count ?? 0) === 0;
}

export async function processCleanupJob(env: MediaCleanupEnvironment, jobId: string): Promise<boolean> {
  const now = new Date().toISOString();
  const leaseUntil = cleanupLeaseUntil();
  const job = await env.DB.prepare(
    "UPDATE cleanup_jobs SET status='processing',attempts=attempts+1,updated_at=?,lease_until=? WHERE id=? AND (status='pending' OR (status='processing' AND lease_until<?)) RETURNING id,couple_id"
  ).bind(now, leaseUntil, jobId, now).first<{ id: string; couple_id: string }>();
  if (!job) {
    const existing = await env.DB.prepare("SELECT status FROM cleanup_jobs WHERE id=?").bind(jobId).first<{ status: string }>();
    return existing?.status === "completed";
  }
  try {
    let cursor: string | undefined;
    do {
      const page = await env.MEDIA.list({ prefix: "moments/" + job.couple_id + "/", cursor, limit: 1000 });
      if (page.objects.length) await env.MEDIA.delete(page.objects.map((item) => item.key));
      cursor = page.truncated ? page.cursor : undefined;
    } while (cursor);
    const completedAt = new Date().toISOString();
    await env.DB.batch([
      env.DB.prepare("UPDATE cleanup_jobs SET status='completed',completed_at=?,updated_at=?,last_error=NULL,lease_until=NULL WHERE id=?")
        .bind(completedAt, completedAt, jobId),
      env.DB.prepare("UPDATE media_cleanup_jobs SET status='completed',completed_at=?,updated_at=?,lease_until=NULL,last_error=NULL WHERE couple_id=? AND status<>'completed'")
        .bind(completedAt, completedAt, job.couple_id)
    ]);
    return true;
  } catch (error) {
    await env.DB.prepare("UPDATE cleanup_jobs SET status='pending',updated_at=?,lease_until=NULL,last_error=? WHERE id=?")
      .bind(new Date().toISOString(), String(error).slice(0, 500), jobId).run();
    return false;
  }
}

export async function processCleanupJobs(env: MediaCleanupEnvironment, limit: number): Promise<void> {
  const now = new Date().toISOString();
  const [coupleJobs, mediaJobs] = await Promise.all([
    env.DB.prepare("SELECT id FROM cleanup_jobs WHERE status<>'completed' ORDER BY updated_at LIMIT ?")
      .bind(limit).all<{ id: string }>(),
    env.DB.prepare("SELECT id FROM media_cleanup_jobs WHERE status<>'completed' AND (next_attempt_at IS NULL OR next_attempt_at<=?) ORDER BY updated_at LIMIT ?")
      .bind(now, limit).all<{ id: string }>()
  ]);
  for (const job of coupleJobs.results ?? []) await processCleanupJob(env, job.id);
  for (const job of mediaJobs.results ?? []) await processMediaCleanupJob(env, job.id);
  await processProfileMediaCleanupJobs(env, limit);
}

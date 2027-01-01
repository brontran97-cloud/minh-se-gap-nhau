import { env } from "cloudflare:workers";
import { describe, expect, it } from "vitest";
import {
  enqueueMediaCleanup,
  processMediaCleanupJob,
  type MediaCleanupEnvironment
} from "../src/media-cleanup";

let sequence = 70_000;
function nextUUID(): string {
  sequence += 1;
  return "00000000-0000-4000-8000-" + String(sequence).padStart(12, "0");
}

const image = Uint8Array.from([0xff, 0xd8, 0xff, 0xd9]);

describe("Durable R2 cleanup retry", () => {
  it("persists a failed R2 deletion and completes it on a later retry", async () => {
    const coupleId = nextUUID();
    const requesterId = nextUUID();
    const key = "moments/" + coupleId + "/" + nextUUID() + ".jpg";
    await env.MEDIA.put(key, image, { httpMetadata: { contentType: "image/jpeg" } });
    const jobId = await enqueueMediaCleanup(env, key, coupleId, requesterId);

    const failingMedia = {
      async delete() {
        throw new Error("injected_r2_delete_failure");
      }
    } as unknown as R2Bucket;
    const failed = await processMediaCleanupJob({
      DB: env.DB,
      MEDIA: failingMedia
    } as MediaCleanupEnvironment, jobId);

    expect(failed).toBe(false);
    const pending = await env.DB.prepare(
      "SELECT status,attempts,next_attempt_at,lease_until,last_error FROM media_cleanup_jobs WHERE id=?"
    ).bind(jobId).first<{
      status: string;
      attempts: number;
      next_attempt_at: string | null;
      lease_until: string | null;
      last_error: string | null;
    }>();
    expect(pending?.status).toBe("pending");
    expect(pending?.attempts).toBe(1);
    expect(pending?.next_attempt_at).not.toBeNull();
    expect(pending?.lease_until).toBeNull();
    expect(pending?.last_error).toContain("injected_r2_delete_failure");
    expect(await env.MEDIA.head(key)).not.toBeNull();

    await env.DB.prepare("UPDATE media_cleanup_jobs SET next_attempt_at=? WHERE id=?")
      .bind(new Date(Date.now() - 1000).toISOString(), jobId).run();

    const retried = await processMediaCleanupJob(env, jobId);
    expect(retried).toBe(true);
    const completed = await env.DB.prepare(
      "SELECT status,attempts,completed_at,last_error FROM media_cleanup_jobs WHERE id=?"
    ).bind(jobId).first<{
      status: string;
      attempts: number;
      completed_at: string | null;
      last_error: string | null;
    }>();
    expect(completed?.status).toBe("completed");
    expect(completed?.attempts).toBe(2);
    expect(completed?.completed_at).not.toBeNull();
    expect(completed?.last_error).toBeNull();
    expect(await env.MEDIA.head(key)).toBeNull();
  });

  it("reclaims an expired processing lease after a worker interruption", async () => {
    const coupleId = nextUUID();
    const requesterId = nextUUID();
    const key = "moments/" + coupleId + "/" + nextUUID() + ".jpg";
    await env.MEDIA.put(key, image);
    const jobId = await enqueueMediaCleanup(env, key, coupleId, requesterId);
    await env.DB.prepare(
      "UPDATE media_cleanup_jobs SET status='processing',attempts=1,lease_until=?,updated_at=? WHERE id=?"
    ).bind(
      new Date(Date.now() - 60_000).toISOString(),
      new Date(Date.now() - 120_000).toISOString(),
      jobId
    ).run();

    const completed = await processMediaCleanupJob(env, jobId);
    expect(completed).toBe(true);
    const job = await env.DB.prepare(
      "SELECT status,attempts,lease_until FROM media_cleanup_jobs WHERE id=?"
    ).bind(jobId).first<{ status: string; attempts: number; lease_until: string | null }>();
    expect(job?.status).toBe("completed");
    expect(job?.attempts).toBe(2);
    expect(job?.lease_until).toBeNull();
    expect(await env.MEDIA.head(key)).toBeNull();
  });
});

import { SELF } from "cloudflare:test";
import { env } from "cloudflare:workers";
import { describe, expect, it } from "vitest";
import {
  enqueueProfileMediaCleanup,
  processProfileMediaCleanupJob
} from "../src/media-cleanup";

const TEST_JWT_SECRET = "test-only-worker-secret-not-for-production";
const jpeg = Uint8Array.from([0xff, 0xd8, 0xff, 0xd9]).buffer;
let sequence = 90_000;

function nextUUID(): string {
  sequence += 1;
  return "00000000-0000-4000-8000-" + String(sequence).padStart(12, "0");
}

function base64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("=", "").replaceAll("+", "-").replaceAll("/", "_");
}

async function accessToken(userId: string, email: string): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = base64Url(new TextEncoder().encode(JSON.stringify({ alg: "HS256", typ: "JWT" })));
  const payload = base64Url(new TextEncoder().encode(JSON.stringify({
    sub: userId,
    email,
    iss: "minh-se-gap-nhau",
    aud: "minh-se-gap-nhau-ios",
    iat: now,
    exp: now + 900,
    auth_version: 0
  })));
  const input = header + "." + payload;
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(TEST_JWT_SECRET),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"]
  );
  const signature = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(input)));
  return input + "." + base64Url(signature);
}

async function seedUser(avatarKey: string | null = null, userId: string = nextUUID()) {
  const id = userId;
  const email = id + "@test.invalid";
  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare(
      "INSERT INTO users (id,email,created_at,updated_at,auth_version) VALUES (?,?,?, ?,0)"
    ).bind(id, email, now, now),
    env.DB.prepare(
      "INSERT INTO profiles (user_id,display_name,avatar_key,updated_at) VALUES (?,?,?,?)"
    ).bind(id, "Avatar Test", avatarKey, now)
  ]);
  return { id, email, token: await accessToken(id, email) };
}

async function uploadAvatar(token: string) {
  return SELF.fetch("https://worker.test/v1/me/avatar", {
    method: "POST",
    headers: {
      Authorization: "Bearer " + token,
      "Content-Type": "image/jpeg"
    },
    body: jpeg
  });
}

describe("Durable profile avatar cleanup", () => {
  it("atomically replaces the avatar and removes the previous object", async () => {
    const userId = nextUUID();
    const oldKey = "profiles/" + userId + "/old.jpg";
    const user = await seedUser(oldKey, userId);
    await env.MEDIA.put(oldKey, jpeg, { httpMetadata: { contentType: "image/jpeg" } });
    const retainedJobId = await enqueueProfileMediaCleanup(env, oldKey, user.id);
    expect(await processProfileMediaCleanupJob(env, retainedJobId)).toBe(true);

    const response = await uploadAvatar(user.token);
    expect(response.status).toBe(200);
    const body = await response.json() as {
      avatar_key: string;
      previous_avatar_cleanup_complete: boolean;
    };
    expect(body.avatar_key).not.toBe(oldKey);
    expect(body.previous_avatar_cleanup_complete).toBe(true);

    const profile = await env.DB.prepare(
      "SELECT avatar_key FROM profiles WHERE user_id=?"
    ).bind(user.id).first<{ avatar_key: string | null }>();
    expect(profile?.avatar_key).toBe(body.avatar_key);
    expect(await env.MEDIA.head(body.avatar_key)).not.toBeNull();
    expect(await env.MEDIA.head(oldKey)).toBeNull();

    const job = await env.DB.prepare(
      "SELECT status,last_error FROM profile_media_cleanup_jobs WHERE object_key=?"
    ).bind(oldKey).first<{ status: string; last_error: string | null }>();
    expect(job?.status).toBe("completed");
    expect(job?.last_error).toBeNull();
  });

  it("clears the avatar pointer and deletes the object through the durable queue", async () => {
    const userId = nextUUID();
    const avatarKey = "profiles/" + userId + "/delete.jpg";
    const user = await seedUser(avatarKey, userId);
    await env.MEDIA.put(avatarKey, jpeg, { httpMetadata: { contentType: "image/jpeg" } });
    const retainedJobId = await enqueueProfileMediaCleanup(env, avatarKey, user.id);
    expect(await processProfileMediaCleanupJob(env, retainedJobId)).toBe(true);

    const response = await SELF.fetch("https://worker.test/v1/me/avatar", {
      method: "DELETE",
      headers: { Authorization: "Bearer " + user.token }
    });
    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({ deleted: true, cleanup_complete: true });

    const profile = await env.DB.prepare(
      "SELECT avatar_key FROM profiles WHERE user_id=?"
    ).bind(user.id).first<{ avatar_key: string | null }>();
    expect(profile?.avatar_key).toBeNull();
    expect(await env.MEDIA.head(avatarKey)).toBeNull();

    const job = await env.DB.prepare(
      "SELECT status FROM profile_media_cleanup_jobs WHERE object_key=?"
    ).bind(avatarKey).first<{ status: string }>();
    expect(job?.status).toBe("completed");
  });

  it("does not report completion while an earlier avatar deletion is waiting for retry", async () => {
    const user = await seedUser();
    const avatarKey = "profiles/" + user.id + "/pending-delete.jpg";
    await env.MEDIA.put(avatarKey, jpeg);
    const jobId = await enqueueProfileMediaCleanup(env, avatarKey, user.id);
    await env.DB.prepare(
      "UPDATE profile_media_cleanup_jobs SET next_attempt_at=? WHERE id=?"
    ).bind(new Date(Date.now() + 60_000).toISOString(), jobId).run();

    const first = await SELF.fetch("https://worker.test/v1/me/avatar", {
      method: "DELETE",
      headers: { Authorization: "Bearer " + user.token }
    });
    expect(first.status).toBe(202);
    expect(await first.json()).toMatchObject({ deleted: true, cleanup_complete: false });
    expect(await env.MEDIA.head(avatarKey)).not.toBeNull();

    await env.DB.prepare(
      "UPDATE profile_media_cleanup_jobs SET next_attempt_at=? WHERE id=?"
    ).bind(new Date(Date.now() - 1000).toISOString(), jobId).run();

    const retry = await SELF.fetch("https://worker.test/v1/me/avatar", {
      method: "DELETE",
      headers: { Authorization: "Bearer " + user.token }
    });
    expect(retry.status).toBe(200);
    expect(await retry.json()).toMatchObject({ deleted: true, cleanup_complete: true });
    expect(await env.MEDIA.head(avatarKey)).toBeNull();
  });

  it("persists R2 delete failure and completes it on a later retry", async () => {
    const user = await seedUser();
    const avatarKey = "profiles/" + user.id + "/retry.jpg";
    await env.MEDIA.put(avatarKey, jpeg);
    const jobId = await enqueueProfileMediaCleanup(env, avatarKey, user.id);

    const failingMedia = {
      async delete() {
        throw new Error("injected_profile_r2_delete_failure");
      }
    } as unknown as R2Bucket;
    const failed = await processProfileMediaCleanupJob({
      DB: env.DB,
      MEDIA: failingMedia
    }, jobId);
    expect(failed).toBe(false);

    const pending = await env.DB.prepare(
      "SELECT status,attempts,next_attempt_at,lease_until,last_error FROM profile_media_cleanup_jobs WHERE id=?"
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
    expect(pending?.last_error).toContain("injected_profile_r2_delete_failure");
    expect(await env.MEDIA.head(avatarKey)).not.toBeNull();

    await env.DB.prepare(
      "UPDATE profile_media_cleanup_jobs SET next_attempt_at=? WHERE id=?"
    ).bind(new Date(Date.now() - 1000).toISOString(), jobId).run();
    expect(await processProfileMediaCleanupJob(env, jobId)).toBe(true);
    expect(await env.MEDIA.head(avatarKey)).toBeNull();

    const completed = await env.DB.prepare(
      "SELECT status,attempts,completed_at,last_error FROM profile_media_cleanup_jobs WHERE id=?"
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
  });

  it("never deletes a currently referenced avatar and can enqueue it again after replacement", async () => {
    const userId = nextUUID();
    const avatarKey = "profiles/" + userId + "/current.jpg";
    const user = await seedUser(avatarKey, userId);
    await env.MEDIA.put(avatarKey, jpeg);
    const jobId = await enqueueProfileMediaCleanup(env, avatarKey, user.id);

    expect(await processProfileMediaCleanupJob(env, jobId)).toBe(true);
    expect(await env.MEDIA.head(avatarKey)).not.toBeNull();
    const retained = await env.DB.prepare(
      "SELECT status,last_error FROM profile_media_cleanup_jobs WHERE id=?"
    ).bind(jobId).first<{ status: string; last_error: string | null }>();
    expect(retained?.status).toBe("completed");
    expect(retained?.last_error).toBe("object_still_referenced");

    await env.DB.prepare("UPDATE profiles SET avatar_key=NULL WHERE user_id=?").bind(user.id).run();
    const requeuedId = await enqueueProfileMediaCleanup(env, avatarKey, user.id);
    expect(requeuedId).toBe(jobId);
    expect(await processProfileMediaCleanupJob(env, requeuedId)).toBe(true);
    expect(await env.MEDIA.head(avatarKey)).toBeNull();
  });

  it("keeps only the canonical avatar when two uploads race", async () => {
    const userId = nextUUID();
    const oldKey = "profiles/" + userId + "/race-old.jpg";
    const user = await seedUser(oldKey, userId);
    await env.MEDIA.put(oldKey, jpeg);

    const responses = await Promise.all([
      uploadAvatar(user.token),
      uploadAvatar(user.token)
    ]);
    expect(responses.map(response => response.status).every(status => status === 200 || status === 409)).toBe(true);

    const profile = await env.DB.prepare(
      "SELECT avatar_key FROM profiles WHERE user_id=?"
    ).bind(user.id).first<{ avatar_key: string | null }>();
    expect(profile?.avatar_key).not.toBeNull();
    expect(await env.MEDIA.head(profile!.avatar_key!)).not.toBeNull();
    expect(await env.MEDIA.head(oldKey)).toBeNull();

    const objects = await env.MEDIA.list({ prefix: "profiles/" + user.id + "/" });
    expect(objects.objects.map(object => object.key)).toEqual([profile!.avatar_key]);

    const outstanding = await env.DB.prepare(
      "SELECT COUNT(*) AS count FROM profile_media_cleanup_jobs WHERE owner_user_id=? AND status<>'completed'"
    ).bind(user.id).first<{ count: number }>();
    expect(outstanding?.count).toBe(0);
  });
});

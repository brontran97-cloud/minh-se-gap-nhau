import { env } from "cloudflare:workers";
import { readPrivateMedia } from "../src/media-access.ts";
import { runDurableObjectAlarm, runInDurableObject } from "cloudflare:test";
import { describe, expect, it } from "vitest";

const jpeg = Uint8Array.from([0xff, 0xd8, 0xff, 0xd9]).buffer;
let sequence = 100;

function nextUUID(): string {
  sequence += 1;
  return "00000000-0000-4000-8000-" + String(sequence).padStart(12, "0");
}

async function seedCouple(): Promise<{ coupleId: string; userId: string }> {
  const coupleId = nextUUID();
  const userId = nextUUID();
  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare(
      "INSERT INTO users (id,email,created_at,updated_at) VALUES (?,?,?,?)"
    ).bind(userId, userId + "@test.invalid", now, now),
    env.DB.prepare(
      "INSERT INTO profiles (user_id,display_name,updated_at) VALUES (?,?,?)"
    ).bind(userId, "Test User", now),
    env.DB.prepare(
      "INSERT INTO couples (id,created_by,created_at) VALUES (?,?,?)"
    ).bind(coupleId, userId, now),
    env.DB.prepare(
      "INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,1)"
    ).bind(coupleId, userId, now)
  ]);
  return { coupleId, userId };
}

function coupleRoom(coupleId: string) {
  return env.REALTIME.get(env.REALTIME.idFromName(coupleId));
}

function createHeaders(coupleId: string, userId: string): Headers {
  return new Headers({
    "Content-Type": "image/jpeg",
    "X-Couple-Id": coupleId,
    "X-Actor-Id": userId,
    "X-Moment-Caption": "test moment",
    "X-Location-Shared": "false"
  });
}

describe("Private media authorization", () => {
  it("requires an active, non-deleted D1 Moment row before serving its R2 object", async () => {
    const { coupleId, userId } = await seedCouple();
    const momentId = nextUUID();
    const key = "moments/" + coupleId + "/" + momentId + ".jpg";
    const now = new Date().toISOString();
    await env.MEDIA.put(key, jpeg, { httpMetadata: { contentType: "image/jpeg" } });
    await env.DB.prepare(
      "INSERT INTO moments (id,couple_id,author_user_id,storage_key,content_type,created_at) VALUES (?,?,?,?,?,?)"
    ).bind(momentId, coupleId, userId, key, "image/jpeg", now).run();

    const visible = await readPrivateMedia(key, env, userId);
    expect(visible.status).toBe(200);

    await env.DB.prepare("UPDATE moments SET deleted_at=? WHERE id=?").bind(now, momentId).run();
    const deleted = await readPrivateMedia(key, env, userId);
    expect(deleted.status).toBe(404);
    expect(await env.MEDIA.head(key)).not.toBeNull();
  });

  it("allows only the active couple to read the current profile avatar", async () => {
    const { coupleId, userId } = await seedCouple();
    const partnerId = nextUUID();
    const outsiderId = nextUUID();
    const avatarKey = "profiles/" + partnerId + "/" + nextUUID() + ".jpg";
    const now = new Date().toISOString();
    await env.DB.batch([
      env.DB.prepare("INSERT INTO users (id,email,created_at,updated_at) VALUES (?,?,?,?)")
        .bind(partnerId, partnerId + "@test.invalid", now, now),
      env.DB.prepare("INSERT INTO profiles (user_id,display_name,avatar_key,updated_at) VALUES (?,?,?,?)")
        .bind(partnerId, "Partner", avatarKey, now),
      env.DB.prepare("INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,1)")
        .bind(coupleId, partnerId, now),
      env.DB.prepare("INSERT INTO users (id,email,created_at,updated_at) VALUES (?,?,?,?)")
        .bind(outsiderId, outsiderId + "@test.invalid", now, now)
    ]);
    await env.MEDIA.put(avatarKey, jpeg, { httpMetadata: { contentType: "image/jpeg" } });

    expect((await readPrivateMedia(avatarKey, env, userId)).status).toBe(200);
    expect((await readPrivateMedia(avatarKey, env, outsiderId)).status).toBe(404);
  });
});

describe("Couple-scoped media lifecycle", () => {
  it("applies the durable cleanup schema and enforces idempotent object keys", async () => {
    const schema = await env.DB.prepare(
      "SELECT lease_until,next_attempt_at,completed_at FROM media_cleanup_jobs LIMIT 0"
    ).all();
    expect(schema.success).toBe(true);

    const now = new Date().toISOString();
    const objectKey = "moments/schema-test/duplicate.jpg";
    await env.DB.prepare(
      "INSERT INTO media_cleanup_jobs (id,couple_id,object_key,requested_by,status,created_at,updated_at) VALUES (?,?,?,?,'pending',?,?) ON CONFLICT(object_key) DO NOTHING"
    ).bind(nextUUID(), "schema-test", objectKey, "schema-test-user", now, now).run();
    await env.DB.prepare(
      "INSERT INTO media_cleanup_jobs (id,couple_id,object_key,requested_by,status,created_at,updated_at) VALUES (?,?,?,?,'pending',?,?) ON CONFLICT(object_key) DO NOTHING"
    ).bind(nextUUID(), "schema-test", objectKey, "schema-test-user", now, now).run();

    const duplicateCount = await env.DB.prepare(
      "SELECT COUNT(*) AS count FROM media_cleanup_jobs WHERE object_key=?"
    ).bind(objectKey).first<{ count: number }>();
    expect(duplicateCount?.count).toBe(1);
  });

  it("writes R2 and D1 together, then deletes media through a durable cleanup job", async () => {
    const { coupleId, userId } = await seedCouple();
    const room = coupleRoom(coupleId);
    const created = await room.fetch("https://couple.internal/internal/moments/create", {
      method: "POST",
      headers: createHeaders(coupleId, userId),
      body: jpeg
    });

    expect(created.status).toBe(201);
    const moment = await created.json() as { id: string; storage_key: string };
    expect(await env.MEDIA.head(moment.storage_key)).not.toBeNull();

    const deleted = await room.fetch("https://couple.internal/internal/moments/delete/" + moment.id, {
      method: "POST",
      headers: { "X-Couple-Id": coupleId, "X-Actor-Id": userId }
    });
    expect(deleted.status).toBe(200);
    const result = await deleted.json() as { deleted: boolean; media_cleanup_complete: boolean };
    expect(result.deleted).toBe(true);
    expect(result.media_cleanup_complete).toBe(true);
    expect(await env.MEDIA.head(moment.storage_key)).toBeNull();

    const row = await env.DB.prepare(
      "SELECT deleted_at FROM moments WHERE id=?"
    ).bind(moment.id).first<{ deleted_at: string | null }>();
    expect(row?.deleted_at).not.toBeNull();

    const job = await env.DB.prepare(
      "SELECT status FROM media_cleanup_jobs WHERE object_key=?"
    ).bind(moment.storage_key).first<{ status: string }>();
    expect(job?.status).toBe("completed");
  });

  it("closes the media gate before unlink so later uploads are rejected", async () => {
    const { coupleId, userId } = await seedCouple();
    const room = coupleRoom(coupleId);
    const closed = await room.fetch("https://couple.internal/internal/couple/close", {
      method: "POST",
      headers: { "X-Couple-Id": coupleId, "X-Actor-Id": userId }
    });
    expect(closed.status).toBe(200);

    const upload = await room.fetch("https://couple.internal/internal/moments/create", {
      method: "POST",
      headers: createHeaders(coupleId, userId),
      body: jpeg
    });
    expect(upload.status).toBe(409);
    expect(await upload.json()).toMatchObject({ error: "couple_unavailable" });
  });

  it("recovers an orphaned R2 upload from the Durable Object write-ahead intent", async () => {
    const coupleId = nextUUID();
    const momentId = nextUUID();
    const key = "moments/" + coupleId + "/" + momentId + ".jpg";
    const room = coupleRoom(coupleId);
    await env.MEDIA.put(key, jpeg);

    await runInDurableObject(room, async (_instance, state) => {
      await state.storage.put("upload:" + momentId, {
        key,
        momentId,
        createdAt: Date.now()
      });
      await state.storage.setAlarm(Date.now() + 60_000);
    });

    expect(await env.MEDIA.head(key)).not.toBeNull();
    expect(await runDurableObjectAlarm(room)).toBe(true);
    expect(await env.MEDIA.head(key)).toBeNull();

    await runInDurableObject(room, async (_instance, state) => {
      expect(await state.storage.get("upload:" + momentId)).toBeUndefined();
    });
  });

  it("keeps a committed R2 object when recovering a stale upload intent", async () => {
    const { coupleId, userId } = await seedCouple();
    const room = coupleRoom(coupleId);
    const created = await room.fetch("https://couple.internal/internal/moments/create", {
      method: "POST",
      headers: createHeaders(coupleId, userId),
      body: jpeg
    });
    expect(created.status).toBe(201);
    const moment = await created.json() as { id: string; storage_key: string };

    await runInDurableObject(room, async (_instance, state) => {
      await state.storage.put("upload:" + moment.id, {
        key: moment.storage_key,
        momentId: moment.id,
        createdAt: Date.now()
      });
      await state.storage.setAlarm(Date.now() + 60_000);
    });

    expect(await runDurableObjectAlarm(room)).toBe(true);
    expect(await env.MEDIA.head(moment.storage_key)).not.toBeNull();
  });
});

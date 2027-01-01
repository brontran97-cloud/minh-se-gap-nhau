import { SELF } from "cloudflare:test";
import { env } from "cloudflare:workers";
import { describe, expect, it } from "vitest";

const TEST_JWT_SECRET = "test-only-worker-secret-not-for-production";
const image = Uint8Array.from([0xff, 0xd8, 0xff, 0xd9]).buffer;
let sequence = 40_000;

function nextUUID(): string {
  sequence += 1;
  return "00000000-0000-4000-8000-" + String(sequence).padStart(12, "0");
}

function base64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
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
    exp: now + 15 * 60,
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

async function seedAccount() {
  const id = nextUUID();
  const email = id + "@test.invalid";
  const avatarKey = "profiles/" + id + "/" + nextUUID() + ".jpg";
  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare(
      "INSERT INTO users (id,email,created_at,updated_at,auth_version) VALUES (?,?,?, ?,0)"
    ).bind(id, email, now, now),
    env.DB.prepare(
      "INSERT INTO profiles (user_id,display_name,avatar_key,updated_at) VALUES (?,?,?,?)"
    ).bind(id, "Test account", avatarKey, now)
  ]);
  await env.MEDIA.put(avatarKey, image, { httpMetadata: { contentType: "image/jpeg" } });
  return { id, email, avatarKey, token: await accessToken(id, email) };
}

describe("Unlink shared-data isolation", () => {
  it("deletes all couple data and Moment media while preserving both personal accounts and avatars", async () => {
    const owner = await seedAccount();
    const partner = await seedAccount();
    const coupleId = nextUUID();
    const invitationId = nextUUID();
    const reunionId = nextUUID();
    const relationshipId = nextUUID();
    const momentId = nextUUID();
    const operationId = nextUUID();
    const now = new Date().toISOString();
    const momentKey = "moments/" + coupleId + "/" + momentId + ".jpg";
    const inviteTokenHash = await (async () => {
      const bytes = new Uint8Array(await crypto.subtle.digest(
        "SHA-256",
        new TextEncoder().encode("unlink-invitation-" + invitationId)
      ));
      return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
    })();

    await env.DB.batch([
      env.DB.prepare("INSERT INTO couples (id,created_by,created_at) VALUES (?,?,?)")
        .bind(coupleId, owner.id, now),
      env.DB.prepare("INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,1)")
        .bind(coupleId, owner.id, now),
      env.DB.prepare("INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,1)")
        .bind(coupleId, partner.id, now),
      env.DB.prepare("INSERT INTO invitations (id,couple_id,token_hash,created_by,created_at,expires_at) VALUES (?,?,?,?,?,?)")
        .bind(invitationId, coupleId, inviteTokenHash, owner.id, now, new Date(Date.now() + 3600000).toISOString()),
      env.DB.prepare("INSERT INTO reunion_plans (id,couple_id,reunion_at,timezone_id,local_datetime,updated_by,updated_at,last_operation_id) VALUES (?,?,?,?,?,?,?,?)")
        .bind(reunionId, coupleId, "2027-02-01T05:00:00.000Z", "Asia/Ho_Chi_Minh", "2027-02-01T12:00:00", owner.id, now, operationId),
      env.DB.prepare("INSERT INTO relationship_profiles (couple_id,relationship_start_date,timezone_id,updated_by,updated_at,last_operation_id) VALUES (?,?,?,?,?,?)")
        .bind(coupleId, "2020-02-01", "Asia/Ho_Chi_Minh", owner.id, now, nextUUID()),
      env.DB.prepare("INSERT INTO moments (id,couple_id,author_user_id,storage_key,content_type,created_at) VALUES (?,?,?,?,?,?)")
        .bind(momentId, coupleId, owner.id, momentKey, "image/jpeg", now),
      env.DB.prepare("INSERT INTO audit_events (id,couple_id,actor_user_id,event_type,created_at,metadata_json) VALUES (?,?,?,?,?,?)")
        .bind(nextUUID(), coupleId, owner.id, "test_event", now, "{}")
    ]);
    await env.MEDIA.put(momentKey, image, { httpMetadata: { contentType: "image/jpeg" } });

    const response = await SELF.fetch("https://worker.test/v1/couples/me", {
      method: "DELETE",
      headers: { Authorization: "Bearer " + owner.token }
    });
    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({ unlinked: true, cleanup_complete: true });

    for (const [table, column] of [
      ["couples", "id"],
      ["couple_members", "couple_id"],
      ["invitations", "couple_id"],
      ["moments", "couple_id"],
      ["reunion_plans", "couple_id"],
      ["reunion_history", "couple_id"],
      ["relationship_profiles", "couple_id"],
      ["relationship_history", "couple_id"],
      ["audit_events", "couple_id"]
    ] as const) {
      const count = await env.DB.prepare("SELECT COUNT(*) AS count FROM " + table + " WHERE " + column + "=?")
        .bind(coupleId).first<{ count: number }>();
      expect(count?.count, table).toBe(0);
    }

    const cleanup = await env.DB.prepare(
      "SELECT status FROM cleanup_jobs WHERE couple_id=? ORDER BY created_at DESC LIMIT 1"
    ).bind(coupleId).first<{ status: string }>();
    expect(cleanup?.status).toBe("completed");

    const accounts = await env.DB.prepare(
      "SELECT COUNT(*) AS count FROM users WHERE id IN (?,?)"
    ).bind(owner.id, partner.id).first<{ count: number }>();
    const profiles = await env.DB.prepare(
      "SELECT COUNT(*) AS count FROM profiles WHERE user_id IN (?,?)"
    ).bind(owner.id, partner.id).first<{ count: number }>();
    expect(accounts?.count).toBe(2);
    expect(profiles?.count).toBe(2);

    expect(await env.MEDIA.head(momentKey)).toBeNull();
    expect(await env.MEDIA.head(owner.avatarKey)).not.toBeNull();
    expect(await env.MEDIA.head(partner.avatarKey)).not.toBeNull();
  });
});

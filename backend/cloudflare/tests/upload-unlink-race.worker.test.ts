import { SELF } from "cloudflare:test";
import { env } from "cloudflare:workers";
import { describe, expect, it } from "vitest";

const TEST_JWT_SECRET = "test-only-worker-secret-not-for-production";
const jpeg = Uint8Array.from([0xff, 0xd8, 0xff, 0xd9]).buffer;
let sequence = 80_000;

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
    sub: userId, email, iss: "minh-se-gap-nhau", aud: "minh-se-gap-nhau-ios",
    iat: now, exp: now + 900, auth_version: 0
  })));
  const input = header + "." + payload;
  const key = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(TEST_JWT_SECRET),
    { name: "HMAC", hash: "SHA-256" }, false, ["sign"]
  );
  const signature = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(input)));
  return input + "." + base64Url(signature);
}
async function seedUser() {
  const id = nextUUID();
  const email = id + "@test.invalid";
  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare("INSERT INTO users (id,email,created_at,updated_at,auth_version) VALUES (?,?,?, ?,0)")
      .bind(id, email, now, now),
    env.DB.prepare("INSERT INTO profiles (user_id,display_name,updated_at) VALUES (?,?,?)")
      .bind(id, "Race test", now)
  ]);
  return { id, email, token: await accessToken(id, email) };
}

describe("Concurrent Moment upload and unlink", () => {
  it("serializes the race and leaves no couple-scoped R2 object after unlink", async () => {
    const owner = await seedUser();
    const partner = await seedUser();
    const coupleId = nextUUID();
    const now = new Date().toISOString();
    await env.DB.batch([
      env.DB.prepare("INSERT INTO couples (id,created_by,created_at) VALUES (?,?,?)")
        .bind(coupleId, owner.id, now),
      env.DB.prepare("INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,1)")
        .bind(coupleId, owner.id, now),
      env.DB.prepare("INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,1)")
        .bind(coupleId, partner.id, now)
    ]);

    const room = env.REALTIME.get(env.REALTIME.idFromName(coupleId));
    const uploadPromise = room.fetch("https://couple.internal/internal/moments/create", {
      method: "POST",
      headers: {
        "Content-Type": "image/jpeg",
        "X-Couple-Id": coupleId,
        "X-Actor-Id": owner.id,
        "X-Moment-Caption": "race",
        "X-Location-Shared": "false"
      },
      body: jpeg
    });
    const unlinkPromise = SELF.fetch("https://worker.test/v1/couples/me", {
      method: "DELETE",
      headers: { Authorization: "Bearer " + owner.token }
    });

    const [uploaded, unlinked] = await Promise.all([uploadPromise, unlinkPromise]);
    expect([201, 409]).toContain(uploaded.status);
    expect([200, 202]).toContain(unlinked.status);
    expect(await unlinked.json()).toMatchObject({ unlinked: true });

    const coupleCount = await env.DB.prepare("SELECT COUNT(*) AS count FROM couples WHERE id=?")
      .bind(coupleId).first<{ count: number }>();
    const momentCount = await env.DB.prepare("SELECT COUNT(*) AS count FROM moments WHERE couple_id=?")
      .bind(coupleId).first<{ count: number }>();
    expect(coupleCount?.count).toBe(0);
    expect(momentCount?.count).toBe(0);

    const objects = await env.MEDIA.list({ prefix: "moments/" + coupleId + "/" });
    expect(objects.objects).toHaveLength(0);
    const personalAccounts = await env.DB.prepare("SELECT COUNT(*) AS count FROM users WHERE id IN (?,?)")
      .bind(owner.id, partner.id).first<{ count: number }>();
    expect(personalAccounts?.count).toBe(2);
  });
});

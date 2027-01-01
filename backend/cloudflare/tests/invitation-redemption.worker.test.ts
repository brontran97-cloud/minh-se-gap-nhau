import { SELF } from "cloudflare:test";
import { env } from "cloudflare:workers";
import { describe, expect, it } from "vitest";

const TEST_JWT_SECRET = "test-only-worker-secret-not-for-production";
let sequence = 30_000;

function nextUUID(): string {
  sequence += 1;
  return "00000000-0000-4000-8000-" + String(sequence).padStart(12, "0");
}

async function sha256(value: string): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value)));
  return Array.from(digest, (byte) => byte.toString(16).padStart(2, "0")).join("");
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

async function createAccount(): Promise<{ id: string; email: string; token: string }> {
  const id = nextUUID();
  const email = id + "@test.invalid";
  const now = new Date().toISOString();
  await env.DB.prepare(
    "INSERT INTO users (id,email,created_at,updated_at,auth_version) VALUES (?,?,?,?,0)"
  ).bind(id, email, now, now).run();
  return { id, email, token: await accessToken(id, email) };
}

async function createInvitation() {
  const owner = await createAccount();
  const inviteeA = await createAccount();
  const inviteeB = await createAccount();
  const coupleId = nextUUID();
  const invitationId = nextUUID();
  const token = "single-use-invitation-" + nextUUID();
  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare("INSERT INTO couples (id,created_by,created_at) VALUES (?,?,?)")
      .bind(coupleId, owner.id, now),
    env.DB.prepare("INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,1)")
      .bind(coupleId, owner.id, now),
    env.DB.prepare("INSERT INTO invitations (id,couple_id,token_hash,created_by,created_at,expires_at) VALUES (?,?,?,?,?,?)")
      .bind(invitationId, coupleId, await sha256(token), owner.id, now, new Date(Date.now() + 60 * 60 * 1000).toISOString())
  ]);
  return { coupleId, invitationId, token, inviteeA, inviteeB };
}

async function redeem(token: string, bearerToken: string): Promise<Response> {
  return SELF.fetch("https://worker.test/v1/invitations/redeem", {
    method: "POST",
    headers: {
      Authorization: "Bearer " + bearerToken,
      "Content-Type": "application/json"
    },
    body: JSON.stringify({ token })
  });
}

describe("Invitation redemption concurrency", () => {
  it("allows exactly one of two concurrent invitees to redeem a single-use invitation", async () => {
    const { coupleId, invitationId, token, inviteeA, inviteeB } = await createInvitation();

    const results = await Promise.all([
      redeem(token, inviteeA.token),
      redeem(token, inviteeB.token)
    ]);

    const successful = results.filter((response) => response.status === 200);
    const rejected = results.filter((response) => response.status !== 200);
    expect(successful).toHaveLength(1);
    expect(rejected).toHaveLength(1);
    expect([400, 409]).toContain(rejected[0].status);

    const members = await env.DB.prepare(
      "SELECT user_id FROM couple_members WHERE couple_id=? AND is_active=1 ORDER BY user_id"
    ).bind(coupleId).all<{ user_id: string }>();
    expect(members.results).toHaveLength(2);

    const invitation = await env.DB.prepare(
      "SELECT redeemed_by,redeemed_at FROM invitations WHERE id=?"
    ).bind(invitationId).first<{ redeemed_by: string | null; redeemed_at: string | null }>();
    expect(invitation?.redeemed_by).not.toBeNull();
    expect(invitation?.redeemed_at).not.toBeNull();
    expect([inviteeA.id, inviteeB.id]).toContain(invitation?.redeemed_by);

    const replay = invitation?.redeemed_by === inviteeA.id ? inviteeB.token : inviteeA.token;
    const replayed = await redeem(token, replay);
    expect(replayed.status).toBe(400);
  });

  it("rejects an expired invitation without changing membership", async () => {
    const { coupleId, invitationId, token, inviteeA } = await createInvitation();
    await env.DB.prepare("UPDATE invitations SET expires_at=? WHERE id=?")
      .bind(new Date(Date.now() - 1000).toISOString(), invitationId).run();

    const response = await redeem(token, inviteeA.token);
    expect(response.status).toBe(400);

    const members = await env.DB.prepare(
      "SELECT COUNT(*) AS count FROM couple_members WHERE couple_id=? AND is_active=1"
    ).bind(coupleId).first<{ count: number }>();
    expect(members?.count).toBe(1);
  });
});

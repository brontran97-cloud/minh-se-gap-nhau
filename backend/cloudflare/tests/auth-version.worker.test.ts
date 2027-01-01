import { SELF } from "cloudflare:test";
import { env } from "cloudflare:workers";
import { describe, expect, it } from "vitest";

const TEST_JWT_SECRET = "test-only-worker-secret-not-for-production";
let sequence = 900;

function nextUUID(): string {
  sequence += 1;
  return "00000000-0000-4000-8000-" + String(sequence).padStart(12, "0");
}

function base64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}

async function accessToken(subject: string, email: string, authVersion: number): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = base64Url(new TextEncoder().encode(JSON.stringify({ alg: "HS256", typ: "JWT" })));
  const payload = base64Url(new TextEncoder().encode(JSON.stringify({
    sub: subject,
    email,
    iss: "minh-se-gap-nhau",
    aud: "minh-se-gap-nhau-ios",
    iat: now,
    exp: now + 15 * 60,
    auth_version: authVersion
  })));
  const signingInput = header + "." + payload;
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(TEST_JWT_SECRET),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"]
  );
  const signature = new Uint8Array(await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(signingInput)
  ));
  return signingInput + "." + base64Url(signature);
}

describe("Access token version revocation", () => {
  it("rejects old access tokens immediately after password change and accepts the new version", async () => {
    const userId = nextUUID();
    const email = userId + "@test.invalid";
    const now = new Date().toISOString();
    await env.DB.prepare(
      "INSERT INTO users (id,email,created_at,updated_at,auth_version) VALUES (?,?,?,?,0)"
    ).bind(userId, email, now, now).run();

    const refreshToken = "refresh-token-before-password-change-" + userId;
    const refreshDigest = new Uint8Array(await crypto.subtle.digest(
      "SHA-256",
      new TextEncoder().encode(refreshToken)
    ));
    const refreshHash = Array.from(refreshDigest, (byte) => byte.toString(16).padStart(2, "0")).join("");
    await env.DB.prepare(
      "INSERT INTO sessions (id,user_id,refresh_token_hash,created_at,expires_at,auth_version) VALUES (?,?,?,?,?,0)"
    ).bind(nextUUID(), userId, refreshHash, now, new Date(Date.now() + 60 * 60 * 1000).toISOString()).run();

    const oldToken = await accessToken(userId, email, 0);
    const before = await SELF.fetch("https://worker.test/v1/me", {
      headers: { Authorization: "Bearer " + oldToken }
    });
    expect(before.status).toBe(200);

    const update = await SELF.fetch("https://worker.test/v1/auth/password/update", {
      method: "POST",
      headers: {
        Authorization: "Bearer " + oldToken,
        "Content-Type": "application/json"
      },
      body: JSON.stringify({ password: "New-strong-password-123" })
    });
    expect(update.status).toBe(200);
    expect(await update.json()).toMatchObject({
      password_updated: true,
      reauthentication_required: true
    });

    const revokedSession = await env.DB.prepare(
      "SELECT revoked_at,auth_version FROM sessions WHERE refresh_token_hash=?"
    ).bind(refreshHash).first<{ revoked_at: string | null; auth_version: number }>();
    expect(revokedSession?.revoked_at).not.toBeNull();
    expect(revokedSession?.auth_version).toBe(0);

    // Simulate a stale refresh record surviving a concurrent/replayed cleanup path:
    // the stored auth_version must still prevent it from minting a token.
    await env.DB.prepare("UPDATE sessions SET revoked_at=NULL WHERE refresh_token_hash=?")
      .bind(refreshHash).run();
    const staleRefresh = await SELF.fetch("https://worker.test/v1/auth/refresh", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ refresh_token: refreshToken })
    });
    expect(staleRefresh.status).toBe(401);

    const rejected = await SELF.fetch("https://worker.test/v1/me", {
      headers: { Authorization: "Bearer " + oldToken }
    });
    expect(rejected.status).toBe(401);

    const freshToken = await accessToken(userId, email, 1);
    const accepted = await SELF.fetch("https://worker.test/v1/me", {
      headers: { Authorization: "Bearer " + freshToken }
    });
    expect(accepted.status).toBe(200);

    const row = await env.DB.prepare(
      "SELECT auth_version FROM users WHERE id=?"
    ).bind(userId).first<{ auth_version: number }>();
    expect(row?.auth_version).toBe(1);
  });
});

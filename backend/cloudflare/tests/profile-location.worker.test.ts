import { SELF } from "cloudflare:test";
import { env } from "cloudflare:workers";
import { describe, expect, it } from "vitest";

const TEST_JWT_SECRET = "test-only-worker-secret-not-for-production";
let sequence = 910_000;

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
async function createAccount() {
  const id = nextUUID();
  const email = id + "@test.invalid";
  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare("INSERT INTO users (id,email,created_at,updated_at,auth_version) VALUES (?,?,?,?,0)")
      .bind(id, email, now, now),
    env.DB.prepare("INSERT INTO profiles (user_id,display_name,updated_at) VALUES (?,?,?)")
      .bind(id, "Test " + sequence, now)
  ]);
  return { id, email, token: await accessToken(id, email) };
}
async function createCouple(firstUserId: string, secondUserId: string) {
  const id = nextUUID();
  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare("INSERT INTO couples (id,created_by,created_at) VALUES (?,?,?)")
      .bind(id, firstUserId, now),
    env.DB.prepare("INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,1)")
      .bind(id, firstUserId, now),
    env.DB.prepare("INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,1)")
      .bind(id, secondUserId, now)
  ]);
  return id;
}
function authenticatedRequest(path: string, token: string, method = "GET", body?: unknown) {
  return SELF.fetch("https://worker.test" + path, {
    method,
    headers: {
      Authorization: "Bearer " + token,
      ...(body ? { "Content-Type": "application/json" } : {})
    },
    ...(body ? { body: JSON.stringify(body) } : {})
  });
}
const hanoiLocation = {
  city: "Hà Nội",
  region: "Hà Nội",
  country: "Việt Nam",
  country_code: "VN",
  latitude: 21.03,
  longitude: 105.85,
  time_zone_id: "Asia/Ho_Chi_Minh"
};
const parisLocation = {
  city: "Paris",
  region: "Île-de-France",
  country: "France",
  country_code: "FR",
  latitude: 48.86,
  longitude: 2.35,
  time_zone_id: "Europe/Paris"
};

describe("Profile location privacy and lifecycle", () => {
  it("lets only the two active partners read coarse city, country and timezone data", async () => {
    const first = await createAccount();
    const second = await createAccount();
    const outsider = await createAccount();
    await createCouple(first.id, second.id);

    const firstSave = await authenticatedRequest("/v1/me/location", first.token, "PUT", hanoiLocation);
    const secondSave = await authenticatedRequest("/v1/me/location", second.token, "PUT", parisLocation);
    expect(firstSave.status).toBe(200);
    expect(secondSave.status).toBe(200);

    const response = await authenticatedRequest("/v1/couples/me", second.token);
    const payload = await response.json() as { membership: { members: Array<Record<string, unknown>> } };
    expect(payload.membership.members).toHaveLength(2);
    expect(payload.membership.members.map((member) => member.email)).toEqual([undefined, undefined]);
    expect(payload.membership.members.map((member) => member.location)).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ city: "Hà Nội", country_code: "VN", time_zone_id: "Asia/Ho_Chi_Minh", latitude: 21.03, longitude: 105.85 }),
        expect.objectContaining({ city: "Paris", country_code: "FR", time_zone_id: "Europe/Paris", latitude: 48.86, longitude: 2.35 })
      ])
    );

    const outsiderResponse = await authenticatedRequest("/v1/couples/me", outsider.token);
    const outsiderPayload = await outsiderResponse.json() as { membership: unknown };
    expect(outsiderPayload.membership).toBeNull();
  });

  it("rejects precise coordinates, invalid ranges, country codes and timezone identifiers", async () => {
    const account = await createAccount();
    const invalidValues = [
      { ...hanoiLocation, latitude: 21.03123 },
      { ...hanoiLocation, longitude: 181 },
      { ...hanoiLocation, country_code: "VNM" },
      { ...hanoiLocation, time_zone_id: "Mars/Olympus" }
    ];
    for (const value of invalidValues) {
      const response = await authenticatedRequest("/v1/me/location", account.token, "PUT", value);
      expect(response.status).toBe(400);
    }
    const count = await env.DB.prepare("SELECT COUNT(*) AS count FROM profile_locations WHERE user_id=?")
      .bind(account.id).first<{ count: number }>();
    expect(count?.count).toBe(0);
  });

  it("clears partner visibility and preserves personal location through unlink", async () => {
    const first = await createAccount();
    const second = await createAccount();
    await createCouple(first.id, second.id);
    await authenticatedRequest("/v1/me/location", first.token, "PUT", hanoiLocation);
    await authenticatedRequest("/v1/me/location", second.token, "PUT", parisLocation);

    const clear = await authenticatedRequest("/v1/me/location", first.token, "DELETE");
    expect(clear.status).toBe(200);
    const afterClear = await authenticatedRequest("/v1/couples/me", second.token);
    const pairPayload = await afterClear.json() as { membership: { members: Array<{ user_id: string; location: unknown }> } };
    expect(pairPayload.membership.members.find((member) => member.user_id === first.id)?.location).toBeNull();

    const restored = await authenticatedRequest("/v1/me/location", second.token);
    expect(restored.status).toBe(200);
    const unlink = await authenticatedRequest("/v1/couples/me", first.token, "DELETE");
    expect([200, 202]).toContain(unlink.status);
    const ownProfile = await authenticatedRequest("/v1/me", second.token);
    const profilePayload = await ownProfile.json() as { profile: { location: { city: string } } };
    expect(profilePayload.profile.location.city).toBe("Paris");
    const noMembership = await authenticatedRequest("/v1/couples/me", second.token);
    expect((await noMembership.json() as { membership: unknown }).membership).toBeNull();
  });
});

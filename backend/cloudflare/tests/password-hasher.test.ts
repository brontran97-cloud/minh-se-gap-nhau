import assert from "node:assert/strict";
import test from "node:test";
import { hashPassword, needsPasswordRehash, verifyPassword } from "../src/password-hasher.ts";

function base64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}

async function createLegacyHash(password: string): Promise<string> {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(password), "PBKDF2", false, ["deriveBits"]);
  const derived = new Uint8Array(await crypto.subtle.deriveBits(
    { name: "PBKDF2", salt, iterations: 120_000, hash: "SHA-256" },
    key,
    256
  ));
  return "pbkdf2-sha256$120000$" + base64Url(salt) + "$" + base64Url(derived);
}

test("new password hashes use the current work factor", async () => {
  const encoded = await hashPassword("a-strong-test-password");
  assert.match(encoded, /^pbkdf2-sha256\$600000\$/);
  assert.equal(await verifyPassword("a-strong-test-password", encoded), true);
  assert.equal(needsPasswordRehash(encoded), false);
});

test("legacy password hashes remain verifiable and request an upgrade", async () => {
  const encoded = await createLegacyHash("legacy-test-password");
  assert.equal(await verifyPassword("legacy-test-password", encoded), true);
  assert.equal(needsPasswordRehash(encoded), true);
  assert.equal(await verifyPassword("wrong-password", encoded), false);
});

test("fixed unknown-account password hash is a valid current-cost hash", async () => {
  const dummyHash = "pbkdf2-sha256$600000$oVsvyNBHmjFM5WK3CPnTIg$NwqzUf_s_XIB9XSrOTJR0J0wZfA9IWaTsVlA0ZsjiRY";
  assert.equal(await verifyPassword("invalid-account-placeholder-only", dummyHash), true);
  assert.equal(await verifyPassword("not-the-placeholder", dummyHash), false);
});

test("malformed and unsupported work factors are rejected before derivation", async () => {
  assert.equal(await verifyPassword("password", "pbkdf2-sha256$999999999$bad$bad"), false);
  assert.equal(await verifyPassword("password", "pbkdf2-sha256$120000$!$!"), false);
  assert.equal(needsPasswordRehash("not-a-hash"), true);
});

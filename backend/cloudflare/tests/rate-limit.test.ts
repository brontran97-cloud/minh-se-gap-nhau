import assert from "node:assert/strict";
import test from "node:test";
import { enforceIdentityRateLimit, enforceRequestRateLimit } from "../src/rate-limit.ts";

test("request rate limit keys isolate route and client address", async () => {
  let captured = "";
  const binding = {
    async limit(input: { key: string }) {
      captured = input.key;
      return { success: true };
    }
  };
  assert.equal(await enforceRequestRateLimit(binding, "/v1/auth/login", "203.0.113.10"), true);
  assert.equal(captured, "request:/v1/auth/login:203.0.113.10");
});

test("identity rate limit hashes email addresses before using them as keys", async () => {
  let captured = "";
  const binding = {
    async limit(input: { key: string }) {
      captured = input.key;
      return { success: false };
    }
  };
  assert.equal(await enforceIdentityRateLimit(binding, "login", "Person@Example.com"), false);
  assert.match(captured, /^login:[a-f0-9]{64}$/);
  assert.equal(captured.includes("Person"), false);
});

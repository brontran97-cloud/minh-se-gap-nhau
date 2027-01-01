import assert from "node:assert/strict";
import test from "node:test";
import { cleanupLeaseUntil, cleanupRetryAt } from "../src/cleanup-policy.ts";

test("cleanup leases are deterministic and bounded", () => {
  assert.equal(cleanupLeaseUntil(0), "1970-01-01T00:02:00.000Z");
});

test("cleanup retry uses exponential backoff", () => {
  assert.equal(cleanupRetryAt(1, 0), "1970-01-01T00:00:02.000Z");
  assert.equal(cleanupRetryAt(2, 0), "1970-01-01T00:00:04.000Z");
  assert.equal(cleanupRetryAt(3, 0), "1970-01-01T00:00:08.000Z");
});

test("cleanup retry caps its delay at one hour", () => {
  assert.equal(cleanupRetryAt(100, 0), "1970-01-01T01:00:00.000Z");
  assert.equal(cleanupRetryAt(Number.NaN, 0), "1970-01-01T00:00:02.000Z");
});

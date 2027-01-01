import assert from "node:assert/strict";
import test from "node:test";
import { isTokenVersionCurrent } from "../src/auth-version.ts";

test("tokens without auth_version remain compatible with version-zero accounts", () => {
  assert.equal(isTokenVersionCurrent(undefined, 0), true);
});

test("password changes invalidate tokens minted against an older auth version", () => {
  assert.equal(isTokenVersionCurrent(0, 1), false);
  assert.equal(isTokenVersionCurrent(1, 1), true);
});

test("invalid account and token versions are rejected", () => {
  assert.equal(isTokenVersionCurrent(-1, 0), false);
  assert.equal(isTokenVersionCurrent(1.5, 1), false);
  assert.equal(isTokenVersionCurrent(1, -1), false);
});

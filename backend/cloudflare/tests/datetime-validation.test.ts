import assert from "node:assert/strict";
import test from "node:test";
import { isValidIanaTimeZone, localDateTimeMatchesInstant } from "../src/datetime-validation.ts";

test("accepts valid IANA zones and rejects unknown or oversized zones", () => {
  assert.equal(isValidIanaTimeZone("Asia/Ho_Chi_Minh"), true);
  assert.equal(isValidIanaTimeZone("America/New_York"), true);
  assert.equal(isValidIanaTimeZone("Mars/Phobos"), false);
  assert.equal(isValidIanaTimeZone("x".repeat(81)), false);
});

test("matches a local datetime to its canonical UTC instant in Vietnam", () => {
  assert.equal(
    localDateTimeMatchesInstant("2027-01-02T12:00:00", "2027-01-02T05:00:00.000Z", "Asia/Ho_Chi_Minh"),
    true
  );
  assert.equal(
    localDateTimeMatchesInstant("2027-01-02T11:00:00", "2027-01-02T05:00:00.000Z", "Asia/Ho_Chi_Minh"),
    false
  );
});

test("rejects DST gaps and mismatched local values", () => {
  assert.equal(
    localDateTimeMatchesInstant("2027-03-14T03:30:00", "2027-03-14T07:30:00.000Z", "America/New_York"),
    true
  );
  assert.equal(
    localDateTimeMatchesInstant("2027-03-14T02:30:00", "2027-03-14T07:30:00.000Z", "America/New_York"),
    false
  );
});

test("rejects malformed local strings, invalid instants and zones", () => {
  assert.equal(localDateTimeMatchesInstant("2027-01-02 12:00:00", "2027-01-02T05:00:00Z", "Asia/Ho_Chi_Minh"), false);
  assert.equal(localDateTimeMatchesInstant("2027-01-02T12:00:00", "not-a-date", "Asia/Ho_Chi_Minh"), false);
  assert.equal(localDateTimeMatchesInstant("2027-01-02T12:00:00", "2027-01-02T05:00:00Z", "Mars/Phobos"), false);
});

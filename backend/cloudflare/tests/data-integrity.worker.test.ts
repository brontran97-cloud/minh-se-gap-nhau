import { env } from "cloudflare:workers";
import { describe, expect, it } from "vitest";

let sequence = 20_000;
function nextUUID(): string {
  sequence += 1;
  return "00000000-0000-4000-8000-" + String(sequence).padStart(12, "0");
}

async function createUser(): Promise<string> {
  const id = nextUUID();
  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare("INSERT INTO users (id,email,created_at,updated_at) VALUES (?,?,?,?)")
      .bind(id, id + "@test.invalid", now, now),
    env.DB.prepare("INSERT INTO profiles (user_id,display_name,updated_at) VALUES (?,?,?)")
      .bind(id, "User " + sequence, now)
  ]);
  return id;
}

async function createCouple(ownerId: string): Promise<string> {
  const id = nextUUID();
  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare("INSERT INTO couples (id,created_by,created_at) VALUES (?,?,?)").bind(id, ownerId, now),
    env.DB.prepare("INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,1)")
      .bind(id, ownerId, now)
  ]);
  return id;
}

describe("Couple membership invariants", () => {
  it("prevents one account from joining two active couples", async () => {
    const ownerId = await createUser();
    await createCouple(ownerId);
    const secondCoupleId = nextUUID();
    const now = new Date().toISOString();
    await env.DB.prepare("INSERT INTO couples (id,created_by,created_at) VALUES (?,?,?)")
      .bind(secondCoupleId, ownerId, now).run();

    await expect(env.DB.prepare(
      "INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,1)"
    ).bind(secondCoupleId, ownerId, now).run()).rejects.toThrow();
  });

  it("prevents a third active member from joining one couple", async () => {
    const ownerId = await createUser();
    const coupleId = await createCouple(ownerId);
    const partnerId = await createUser();
    const thirdId = await createUser();
    const now = new Date().toISOString();
    await env.DB.prepare("INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,1)")
      .bind(coupleId, partnerId, now).run();

    await expect(env.DB.prepare(
      "INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,1)"
    ).bind(coupleId, thirdId, now).run()).rejects.toThrow(/couple_already_has_two_members/);
  });

  it("prevents an inactive member from reactivating into a full couple", async () => {
    const ownerId = await createUser();
    const coupleId = await createCouple(ownerId);
    const partnerId = await createUser();
    const thirdId = await createUser();
    const now = new Date().toISOString();
    await env.DB.batch([
      env.DB.prepare("INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,1)")
        .bind(coupleId, partnerId, now),
      env.DB.prepare("INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,0)")
        .bind(coupleId, thirdId, now)
    ]);

    await expect(env.DB.prepare(
      "UPDATE couple_members SET is_active=1 WHERE couple_id=? AND user_id=?"
    ).bind(coupleId, thirdId).run()).rejects.toThrow(/couple_already_has_two_members/);
  });
});

describe("Shared history idempotency", () => {
  it("records each reunion operation once, including duplicate retries", async () => {
    const ownerId = await createUser();
    const coupleId = await createCouple(ownerId);
    const firstOperation = nextUUID();
    const retryOperation = nextUUID();
    const now = new Date().toISOString();

    await env.DB.prepare(
      "INSERT INTO reunion_plans (id,couple_id,reunion_at,timezone_id,local_datetime,updated_by,updated_at,last_operation_id) VALUES (?,?,?,?,?,?,?,?)"
    ).bind(nextUUID(), coupleId, "2027-02-01T12:00:00.000Z", "UTC", "2027-02-01T12:00:00", ownerId, now, firstOperation).run();

    const update = () => env.DB.prepare(
      "INSERT INTO reunion_plans (id,couple_id,reunion_at,timezone_id,local_datetime,updated_by,updated_at,last_operation_id) VALUES (?,?,?,?,?,?,?,?) ON CONFLICT(couple_id) DO UPDATE SET reunion_at=excluded.reunion_at,timezone_id=excluded.timezone_id,local_datetime=excluded.local_datetime,updated_by=excluded.updated_by,updated_at=excluded.updated_at,last_operation_id=excluded.last_operation_id WHERE NOT EXISTS (SELECT 1 FROM reunion_history WHERE operation_id=excluded.last_operation_id)"
    ).bind(nextUUID(), coupleId, "2027-02-02T12:00:00.000Z", "UTC", "2027-02-02T12:00:00", ownerId, new Date().toISOString(), retryOperation).run();

    await update();
    await update();

    const count = await env.DB.prepare("SELECT COUNT(*) AS count FROM reunion_history WHERE couple_id=?")
      .bind(coupleId).first<{ count: number }>();
    const current = await env.DB.prepare("SELECT last_operation_id FROM reunion_plans WHERE couple_id=?")
      .bind(coupleId).first<{ last_operation_id: string }>();
    expect(count?.count).toBe(2);
    expect(current?.last_operation_id).toBe(retryOperation);
  });

  it("records each relationship operation once, including duplicate retries", async () => {
    const ownerId = await createUser();
    const coupleId = await createCouple(ownerId);
    const firstOperation = nextUUID();
    const retryOperation = nextUUID();
    const now = new Date().toISOString();

    await env.DB.prepare(
      "INSERT INTO relationship_profiles (couple_id,relationship_start_date,timezone_id,updated_by,updated_at,last_operation_id) VALUES (?,?,?,?,?,?)"
    ).bind(coupleId, "2020-02-01", "UTC", ownerId, now, firstOperation).run();

    const update = () => env.DB.prepare(
      "INSERT INTO relationship_profiles (couple_id,relationship_start_date,timezone_id,updated_by,updated_at,last_operation_id) VALUES (?,?,?,?,?,?) ON CONFLICT(couple_id) DO UPDATE SET relationship_start_date=excluded.relationship_start_date,timezone_id=excluded.timezone_id,updated_by=excluded.updated_by,updated_at=excluded.updated_at,last_operation_id=excluded.last_operation_id WHERE NOT EXISTS (SELECT 1 FROM relationship_history WHERE operation_id=excluded.last_operation_id)"
    ).bind(coupleId, "2020-03-01", "UTC", ownerId, new Date().toISOString(), retryOperation).run();

    await update();
    await update();

    const count = await env.DB.prepare("SELECT COUNT(*) AS count FROM relationship_history WHERE couple_id=?")
      .bind(coupleId).first<{ count: number }>();
    const current = await env.DB.prepare("SELECT last_operation_id FROM relationship_profiles WHERE couple_id=?")
      .bind(coupleId).first<{ last_operation_id: string }>();
    expect(count?.count).toBe(2);
    expect(current?.last_operation_id).toBe(retryOperation);
  });
});

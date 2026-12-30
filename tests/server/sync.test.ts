import { afterEach, beforeEach, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import { buildServer } from "../../src/server/app.js";
import { runMigrations } from "../../src/server/db/migrations.js";
import { closeDatabase, openDatabase, type DatabaseHandle } from "../../src/server/db/sqlite.js";

const DEVICE_A = "11111111-1111-4111-8111-111111111111";
const DEVICE_B = "22222222-2222-4222-8222-222222222222";
const HABIT_ID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const ENTRY_ID = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";

function habitData(overrides: Record<string, unknown> = {}) {
  return {
    id: HABIT_ID,
    name: "Read",
    icon: "book.fill",
    colorHex: "#4CAF50",
    createdAt: "2026-02-01T00:00:00.000Z",
    frequency: "Daily",
    targetPerWeek: 7,
    dailyTarget: 1,
    sortOrder: 0,
    reminderEnabled: false,
    reminderType: "Single",
    reminderTime: null,
    reminderTimes: [],
    periodicStartTime: null,
    periodicEndTime: null,
    periodicIntervalHours: 2,
    ...overrides
  };
}

function entryData(overrides: Record<string, unknown> = {}) {
  return {
    id: ENTRY_ID,
    habitId: HABIT_ID,
    date: "2026-02-01T00:00:00.000Z",
    completed: true,
    count: 1,
    ...overrides
  };
}

describe("habit sync", () => {
  let database: DatabaseHandle;
  let app: FastifyInstance;

  beforeEach(() => {
    database = openDatabase(":memory:");
    runMigrations(database);
    app = buildServer({ database, logger: false, registrationLimits: { maxPerWindow: 100 } });
  });

  afterEach(async () => {
    await app.close();
    await closeDatabase(database);
  });

  async function register(username: string) {
    const response = await app.inject({
      method: "POST",
      url: "/api/auth/register",
      payload: { username, deviceId: DEVICE_A, deviceName: "Test Device" }
    });
    expect(response.statusCode).toBe(201);
    return response.json() as { user: { id: string; username: string }; session: { token: string } };
  }

  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  async function push(token: string, payload: Record<string, unknown>): Promise<{ statusCode: number; json: () => any }> {
    const response = await app.inject({
      method: "POST",
      url: "/api/sync",
      headers: { authorization: `Bearer ${token}` },
      payload
    });
    return { statusCode: response.statusCode, json: () => response.json() };
  }

  it("requires authentication and rejects invalid sync payloads", async () => {
    const unauth = await app.inject({ method: "POST", url: "/api/sync", payload: { since: 0, deviceId: DEVICE_A, changes: { habits: [], entries: [] } } });
    expect(unauth.statusCode).toBe(401);

    const { session } = await register("validuser");
    const invalid = await push(session.token, {
      since: 0,
      deviceId: DEVICE_A,
      changes: { habits: [{ id: HABIT_ID, updatedAt: "2026-02-01T00:00:00.000Z", deleted: false, data: habitData({ targetPerWeek: 99 }) }], entries: [] }
    });
    expect(invalid.statusCode).toBe(400);
    expect(invalid.json()).toEqual({ error: "invalid_request" });

    const missingData = await push(session.token, {
      since: 0,
      deviceId: DEVICE_A,
      changes: { habits: [{ id: HABIT_ID, updatedAt: "2026-02-01T00:00:00.000Z", deleted: false }], entries: [] }
    });
    expect(missingData.statusCode).toBe(400);
  });

  it("pushes records and returns them on a fresh pull", async () => {
    const { session } = await register("pulluser");
    const first = await push(session.token, {
      since: 0,
      deviceId: DEVICE_A,
      changes: {
        habits: [{ id: HABIT_ID.toUpperCase(), updatedAt: "2026-02-01T10:00:00.000Z", deleted: false, data: habitData({ id: HABIT_ID.toUpperCase() }) }],
        entries: [{ id: ENTRY_ID, updatedAt: "2026-02-01T11:00:00.000Z", deleted: false, data: entryData() }]
      }
    });
    expect(first.statusCode).toBe(200);
    expect(first.json().revision).toBe(1);
    expect(first.json().applied).toBe(2);
    expect(first.json().changes.habits.map((record: { id: string }) => record.id)).toEqual([HABIT_ID]);
    expect(first.json().changes.entries.map((record: { id: string }) => record.id)).toEqual([ENTRY_ID]);

    const pull = await push(session.token, { since: 0, deviceId: DEVICE_B, changes: { habits: [], entries: [] } });
    expect(pull.json().revision).toBe(1);
    expect(pull.json().changes.habits).toHaveLength(1);
    expect(pull.json().changes.habits[0].data.name).toBe("Read");
    expect(pull.json().changes.entries).toHaveLength(1);
    expect(pull.json().applied).toBe(0);

    const incremental = await push(session.token, { since: 1, deviceId: DEVICE_B, changes: { habits: [], entries: [] } });
    expect(incremental.json().changes.habits).toEqual([]);
    expect(incremental.json().changes.entries).toEqual([]);
  });

  it("accepts records with omitted optional reminder dates and normalizes them to null", async () => {
    const { session } = await register("optionaldates");
    const data = habitData();
    delete (data as Record<string, unknown>).reminderTime;
    delete (data as Record<string, unknown>).periodicStartTime;
    delete (data as Record<string, unknown>).periodicEndTime;
    const response = await push(session.token, {
      since: 0,
      deviceId: DEVICE_A,
      changes: { habits: [{ id: HABIT_ID, updatedAt: "2026-02-01T10:00:00.000Z", deleted: false, data }], entries: [] }
    });
    expect(response.statusCode).toBe(200);
    expect(response.json().changes.habits[0].data.reminderTime).toBeNull();
    expect(response.json().changes.habits[0].data.periodicStartTime).toBeNull();
    expect(response.json().changes.habits[0].data.periodicEndTime).toBeNull();
  });

  it("treats identical retransmissions as no-ops without bumping revisions", async () => {
    const { session } = await register("idempotent");
    const record = { id: HABIT_ID, updatedAt: "2026-02-01T10:00:00.000Z", deleted: false, data: habitData() };
    const first = await push(session.token, { since: 0, deviceId: DEVICE_A, changes: { habits: [record], entries: [] } });
    expect(first.json().revision).toBe(1);
    const second = await push(session.token, { since: 1, deviceId: DEVICE_A, changes: { habits: [record], entries: [] } });
    expect(second.json().revision).toBe(1);
    expect(second.json().applied).toBe(0);
    expect(second.json().changes.habits.map((item: { id: string }) => item.id)).toEqual([HABIT_ID]);
  });

  it("resolves conflicts by later updatedAt and deterministic device tie-break", async () => {
    const { session } = await register("conflictuser");
    await push(session.token, {
      since: 0,
      deviceId: DEVICE_A,
      changes: { habits: [{ id: HABIT_ID, updatedAt: "2026-02-01T10:00:00.000Z", deleted: false, data: habitData({ name: "Base" }) }], entries: [] }
    });

    const later = await push(session.token, {
      since: 1,
      deviceId: DEVICE_B,
      changes: { habits: [{ id: HABIT_ID, updatedAt: "2026-02-01T12:00:00.000Z", deleted: false, data: habitData({ name: "Later" }) }], entries: [] }
    });
    expect(later.json().revision).toBe(2);
    expect(later.json().changes.habits[0].data.name).toBe("Later");

    const stale = await push(session.token, {
      since: 2,
      deviceId: DEVICE_A,
      changes: { habits: [{ id: HABIT_ID, updatedAt: "2026-02-01T11:00:00.000Z", deleted: false, data: habitData({ name: "Stale" }) }], entries: [] }
    });
    expect(stale.json().revision).toBe(2);
    expect(stale.json().conflicts).toBe(1);
    expect(stale.json().changes.habits).toHaveLength(1);
    expect(stale.json().changes.habits[0].data.name).toBe("Later");

    // Same timestamp: the lexicographically larger device id wins deterministically.
    const tieA = await push(session.token, {
      since: 2,
      deviceId: DEVICE_A,
      changes: { habits: [{ id: HABIT_ID, updatedAt: "2026-02-01T12:00:00.000Z", deleted: false, data: habitData({ name: "From A" }) }], entries: [] }
    });
    expect(tieA.json().conflicts).toBe(1);
    expect(tieA.json().changes.habits[0].data.name).toBe("Later");

    const tieB = await push(session.token, {
      since: 2,
      deviceId: DEVICE_B,
      changes: { habits: [{ id: HABIT_ID, updatedAt: "2026-02-01T12:00:00.000Z", deleted: false, data: habitData({ name: "From B" }) }], entries: [] }
    });
    expect(tieB.json().applied).toBe(1);
    expect(tieB.json().changes.habits[0].data.name).toBe("From B");
  });

  it("propagates deletions as tombstones and lets newer edits resurrect", async () => {
    const { session } = await register("deleteuser");
    await push(session.token, {
      since: 0,
      deviceId: DEVICE_A,
      changes: {
        habits: [{ id: HABIT_ID, updatedAt: "2026-02-01T10:00:00.000Z", deleted: false, data: habitData() }],
        entries: [{ id: ENTRY_ID, updatedAt: "2026-02-01T10:00:00.000Z", deleted: false, data: entryData() }]
      }
    });

    const deletion = await push(session.token, {
      since: 1,
      deviceId: DEVICE_B,
      changes: {
        habits: [{ id: HABIT_ID, updatedAt: "2026-02-01T12:00:00.000Z", deleted: true, data: null }],
        entries: [{ id: ENTRY_ID, updatedAt: "2026-02-01T12:00:00.000Z", deleted: true, data: null }]
      }
    });
    expect(deletion.json().revision).toBe(2);
    expect(deletion.json().changes.habits[0]).toMatchObject({ id: HABIT_ID, deleted: true, data: null });

    const pull = await push(session.token, { since: 1, deviceId: DEVICE_A, changes: { habits: [], entries: [] } });
    expect(pull.json().changes.habits[0].deleted).toBe(true);
    expect(pull.json().changes.entries[0].deleted).toBe(true);

    const oldEdit = await push(session.token, {
      since: 2,
      deviceId: DEVICE_A,
      changes: { habits: [{ id: HABIT_ID, updatedAt: "2026-02-01T11:00:00.000Z", deleted: false, data: habitData({ name: "Old" }) }], entries: [] }
    });
    expect(oldEdit.json().conflicts).toBe(1);
    expect(oldEdit.json().changes.habits[0].deleted).toBe(true);

    const resurrect = await push(session.token, {
      since: 2,
      deviceId: DEVICE_A,
      changes: { habits: [{ id: HABIT_ID, updatedAt: "2026-02-01T13:00:00.000Z", deleted: false, data: habitData({ name: "Reborn" }) }], entries: [] }
    });
    expect(resurrect.json().revision).toBe(3);
    expect(resurrect.json().changes.habits[0]).toMatchObject({ deleted: false });
    expect(resurrect.json().changes.habits[0].data.name).toBe("Reborn");
  });

  it("keeps accounts isolated even when record ids match", async () => {
    const alice = await register("alice");
    const bob = await register("bob");

    await push(alice.session.token, {
      since: 0,
      deviceId: DEVICE_A,
      changes: { habits: [{ id: HABIT_ID, updatedAt: "2026-02-01T10:00:00.000Z", deleted: false, data: habitData({ name: "Alice Habit" }) }], entries: [] }
    });

    const bobPull = await push(bob.session.token, { since: 0, deviceId: DEVICE_B, changes: { habits: [], entries: [] } });
    expect(bobPull.json().revision).toBe(0);
    expect(bobPull.json().changes.habits).toEqual([]);
    expect(bobPull.json().changes.entries).toEqual([]);

    await push(bob.session.token, {
      since: 0,
      deviceId: DEVICE_B,
      changes: { habits: [{ id: HABIT_ID, updatedAt: "2026-02-01T09:00:00.000Z", deleted: false, data: habitData({ name: "Bob Habit" }) }], entries: [] }
    });

    const alicePull = await push(alice.session.token, { since: 0, deviceId: DEVICE_A, changes: { habits: [], entries: [] } });
    expect(alicePull.json().changes.habits).toHaveLength(1);
    expect(alicePull.json().changes.habits[0].data.name).toBe("Alice Habit");
  });

  it("resynchronizes fully when a client cursor is ahead of the server", async () => {
    const { session } = await register("cursoruser");
    await push(session.token, {
      since: 0,
      deviceId: DEVICE_A,
      changes: { habits: [{ id: HABIT_ID, updatedAt: "2026-02-01T10:00:00.000Z", deleted: false, data: habitData() }], entries: [] }
    });
    const ahead = await push(session.token, { since: 99, deviceId: DEVICE_A, changes: { habits: [], entries: [] } });
    expect(ahead.json().revision).toBe(1);
    expect(ahead.json().changes.habits).toHaveLength(1);
  });
});

import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { FastifyInstance } from "fastify";
import { buildServer } from "../src/server/app.js";
import { authFetch, connectSyncAccount, registerSyncAccount } from "../src/web/services/syncAuthService";
import { db, getHabitsWithEntries } from "../src/web/db/database";
import { createHabit, deleteHabit, resetAllData, toggleHabitDate, updateHabit } from "../src/web/services/repository";
import { replaceLocalDataWithAccount, syncWithAccount, SyncAccountMismatchError } from "../src/web/services/syncService";
import { runMigrations } from "../src/server/db/migrations.js";
import { closeDatabase, openDatabase, type DatabaseHandle } from "../src/server/db/sqlite.js";
import type { HabitFormValues } from "../src/web/services/repository";

const DEVICE_A = "11111111-1111-4111-8111-111111111111";
const DEVICE_B = "22222222-2222-4222-8222-222222222222";

const habitValues: HabitFormValues = {
  name: "Read",
  icon: "book.fill",
  colorHex: "#4CAF50",
  frequency: "Daily",
  targetPerWeek: 7,
  dailyTarget: 1,
  reminderEnabled: false,
  reminderType: "Single",
  reminderTimes: [],
  periodicStartTime: "08:00",
  periodicEndTime: "22:00",
  periodicIntervalHours: 2
};

function sleep(ms = 10) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

describe("web habit sync", () => {
  let database: DatabaseHandle;
  let app: FastifyInstance;
  let fetchHandler: (input: RequestInfo | URL, init?: RequestInit) => Promise<Response>;

  beforeEach(async () => {
    database = openDatabase(":memory:");
    runMigrations(database);
    app = buildServer({ database, logger: false, registrationLimits: { maxPerWindow: 100 } });
    fetchHandler = async (input, init) => {
      const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
      const response = await app.inject({
        method: (init?.method ?? "GET") as "GET" | "POST" | "DELETE",
        url,
        headers: init?.headers as Record<string, string> | undefined,
        payload: init?.body ? String(init.body) : undefined
      });
      return new Response(response.body, {
        status: response.statusCode,
        headers: { "content-type": "application/json" }
      });
    };
    vi.stubGlobal("fetch", vi.fn((input: RequestInfo | URL, init?: RequestInit) => fetchHandler(input, init)));

    await Promise.all([
      db.habits.clear(),
      db.entries.clear(),
      db.settings.clear(),
      db.devices.clear(),
      db.syncAccount.clear(),
      db.syncState.clear(),
      db.syncTombstones.clear()
    ]);
  });

  afterEach(async () => {
    vi.unstubAllGlobals();
    await app.close();
    await closeDatabase(database);
  });

  async function wipeLocalDevice() {
    await Promise.all([
      db.habits.clear(),
      db.entries.clear(),
      db.devices.clear(),
      db.syncAccount.clear(),
      db.syncState.clear(),
      db.syncTombstones.clear()
    ]);
  }

  async function register(username: string) {
    return registerSyncAccount(username);
  }

  async function habitByName(name: string) {
    const habits = await getHabitsWithEntries();
    return habits.find((habit) => habit.name === name);
  }

  it("uploads local first-connection data and merges with existing server data", async () => {
    const localHabit = await createHabit({ ...habitValues, name: "Local Habit" });
    await toggleHabitDate({ ...localHabit, entries: [] }, new Date(2026, 1, 5, 12), 0);
    const { account } = await register("mergeuser");

    // Simulate another device having pushed a server-side habit before this browser connects.
    const remoteHabitId = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
    await authFetch(
      "/api/sync",
      {
        method: "POST",
        body: JSON.stringify({
          since: 0,
          deviceId: DEVICE_B,
          changes: {
            habits: [
              {
                id: remoteHabitId,
                updatedAt: "2026-02-01T10:00:00.000Z",
                deleted: false,
                data: {
                  id: remoteHabitId,
                  name: "Remote Habit",
                  icon: "star.fill",
                  colorHex: "#2196F3",
                  createdAt: "2026-02-01T10:00:00.000Z",
                  frequency: "Daily",
                  targetPerWeek: 7,
                  dailyTarget: 1,
                  sortOrder: 1,
                  reminderEnabled: false,
                  reminderType: "Single",
                  reminderTime: null,
                  reminderTimes: [],
                  periodicStartTime: null,
                  periodicEndTime: null,
                  periodicIntervalHours: 2
                }
              }
            ],
            entries: []
          }
        })
      },
      account.sessionToken
    );

    const summary = await syncWithAccount(account);
    expect(summary.revision).toBeGreaterThanOrEqual(2);

    const habits = await getHabitsWithEntries();
    expect(habits.map((habit) => habit.name).sort()).toEqual(["Local Habit", "Remote Habit"]);
    const localAfter = habits.find((habit) => habit.name === "Local Habit");
    expect(localAfter?.entries).toHaveLength(1);
  });

  it("supports bidirectional updates and a fresh reinstall restore", async () => {
    const registration = await register("restoreuser");
    const { account, syncCode } = registration;
    const habit = await createHabit({ ...habitValues, name: "Stretch" });
    await toggleHabitDate({ ...habit, entries: [] }, new Date(2026, 1, 6, 12), 0);
    await syncWithAccount(account);

    // Fresh reinstall / second device: only the account credentials remain to sign in.
    await wipeLocalDevice();
    const second = await connectSyncAccount("restoreuser", syncCode);
    await syncWithAccount(second);
    let restored = await habitByName("Stretch");
    expect(restored).toBeDefined();
    expect(restored?.entries).toHaveLength(1);

    // Device B adds a new completion and a second habit, then syncs.
    await toggleHabitDate(restored!, new Date(2026, 1, 7, 12), 0);
    const journal = await createHabit({ ...habitValues, name: "Journal", icon: "pencil" });
    await toggleHabitDate({ ...journal, entries: [] }, new Date(2026, 1, 7, 12), 0);
    await syncWithAccount(second);

    // Device A pulls both devices' changes after reconnecting.
    await wipeLocalDevice();
    const deviceA = await connectSyncAccount("restoreuser", syncCode);
    await syncWithAccount(deviceA);
    restored = await habitByName("Stretch");
    expect(restored?.entries).toHaveLength(2);
    expect(await habitByName("Journal")).toBeDefined();
  });

  it("keeps offline edits and deletions until the server is reachable again", async () => {
    const { account, syncCode } = await register("offlineuser");
    const keep = await createHabit({ ...habitValues, name: "Keep" });
    const remove = await createHabit({ ...habitValues, name: "Remove" });
    await syncWithAccount(account);

    const onlineFetch = fetchHandler;
    fetchHandler = async () => {
      throw new Error("offline");
    };
    await toggleHabitDate({ ...keep, entries: [] }, new Date(2026, 1, 8, 12), 0);
    await deleteHabit(remove.id);
    await expect(syncWithAccount(account)).rejects.toThrow(/unreachable/);

    let habits = await getHabitsWithEntries();
    expect(habits.map((habit) => habit.name)).toEqual(["Keep"]);
    expect(habits[0].entries).toHaveLength(1);

    fetchHandler = onlineFetch;
    await syncWithAccount(account);

    await wipeLocalDevice();
    const reconnected = await connectSyncAccount("offlineuser", syncCode);
    await syncWithAccount(reconnected);
    habits = await getHabitsWithEntries();
    expect(habits.map((habit) => habit.name)).toEqual(["Keep"]);
    expect(habits[0].entries).toHaveLength(1);
  });

  it("propagates deletions through tombstones after a clean reconnect", async () => {
    const { account, syncCode } = await register("deleteuser");
    const habit = await createHabit({ ...habitValues, name: "Temporary" });
    await toggleHabitDate({ ...habit, entries: [] }, new Date(2026, 1, 9, 12), 0);
    await syncWithAccount(account);

    await deleteHabit(habit.id);
    await syncWithAccount(account);

    await wipeLocalDevice();
    const fresh = await connectSyncAccount("deleteuser", syncCode);
    await syncWithAccount(fresh);
    expect(await getHabitsWithEntries()).toHaveLength(0);
  });

  it("resolves concurrent edits by the later update and keeps local newer edits", async () => {
    const { account, syncCode } = await register("conflictweb");
    const habit = await createHabit({ ...habitValues, name: "Base" });
    await syncWithAccount(account);

    // Local edit, then a newer remote edit arrives before this browser syncs.
    await sleep(5);
    await updateHabit({ ...habit, entries: [], updatedAt: habit.updatedAt ?? habit.createdAt }, { ...habitValues, name: "Local Edit" });
    await sleep(5);
    const remoteUpdatedAt = new Date().toISOString();
    await authFetch(
      "/api/sync",
      {
        method: "POST",
        body: JSON.stringify({
          since: 0,
          deviceId: DEVICE_B,
          changes: {
            habits: [
              {
                id: habit.id,
                updatedAt: remoteUpdatedAt,
                deleted: false,
                data: {
                  id: habit.id,
                  name: "Remote Win",
                  icon: habit.icon,
                  colorHex: habit.colorHex,
                  createdAt: habit.createdAt,
                  frequency: habit.frequency,
                  targetPerWeek: habit.targetPerWeek,
                  dailyTarget: habit.dailyTarget,
                  sortOrder: habit.sortOrder,
                  reminderEnabled: habit.reminderEnabled,
                  reminderType: habit.reminderType,
                  reminderTime: null,
                  reminderTimes: [],
                  periodicStartTime: habit.periodicStartTime ?? null,
                  periodicEndTime: habit.periodicEndTime ?? null,
                  periodicIntervalHours: habit.periodicIntervalHours
                }
              }
            ],
            entries: []
          }
        })
      },
      account.sessionToken
    );

    await syncWithAccount(account);
    let habits = await getHabitsWithEntries();
    expect(habits[0].name).toBe("Remote Win");

    // A local edit made after the remote one wins on the next sync and reaches other devices.
    await sleep(5);
    await updateHabit(habits[0], { ...habitValues, name: "Local Newer" });
    await syncWithAccount(account);
    habits = await getHabitsWithEntries();
    expect(habits[0].name).toBe("Local Newer");

    await wipeLocalDevice();
    const fresh = await connectSyncAccount("conflictweb", syncCode);
    await syncWithAccount(fresh);
    habits = await getHabitsWithEntries();
    expect(habits[0].name).toBe("Local Newer");
  });

  it("blocks account mixing and replaces local data only when explicitly requested", async () => {
    const alice = await register("aliceweb");
    const aliceHabit = await createHabit({ ...habitValues, name: "Alice Habit" });
    await syncWithAccount(alice.account);

    const bob = await register("bobweb");
    // Bob's account has its own server data, pushed from another device.
    const bobHabitId = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";
    await authFetch(
      "/api/sync",
      {
        method: "POST",
        body: JSON.stringify({
          since: 0,
          deviceId: DEVICE_A,
          changes: {
            habits: [
              {
                id: bobHabitId,
                updatedAt: "2026-02-02T10:00:00.000Z",
                deleted: false,
                data: {
                  id: bobHabitId,
                  name: "Bob Habit",
                  icon: "star.fill",
                  colorHex: "#9C27B0",
                  createdAt: "2026-02-02T10:00:00.000Z",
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
                  periodicIntervalHours: 2
                }
              }
            ],
            entries: []
          }
        })
      },
      bob.account.sessionToken
    );

    // Local data still belongs to Alice, so syncing as Bob must be blocked without touching either account.
    await expect(syncWithAccount(bob.account)).rejects.toBeInstanceOf(SyncAccountMismatchError);
    let habits = await getHabitsWithEntries();
    expect(habits.map((habit) => habit.name)).toEqual(["Alice Habit"]);
    expect(habits[0].id).toBe(aliceHabit.id);

    await replaceLocalDataWithAccount(bob.account);
    habits = await getHabitsWithEntries();
    expect(habits.map((habit) => habit.name)).toEqual(["Bob Habit"]);

    // Alice's server data is untouched by the local replacement.
    await wipeLocalDevice();
    const aliceAgain = await connectSyncAccount("aliceweb", alice.syncCode);
    await syncWithAccount(aliceAgain);
    habits = await getHabitsWithEntries();
    expect(habits.map((habit) => habit.name)).toEqual(["Alice Habit"]);
  });

  it("propagates reset deletions when sync is connected", async () => {
    const { account, syncCode } = await register("resetuser");
    const habit = await createHabit({ ...habitValues, name: "Reset Me" });
    await syncWithAccount(account);
    await resetAllData();
    await syncWithAccount(account);

    await wipeLocalDevice();
    const fresh = await connectSyncAccount("resetuser", syncCode);
    await syncWithAccount(fresh);
    expect(await getHabitsWithEntries()).toHaveLength(0);
    expect(habit.id).toBeTruthy();
  });

  it("leaves device preferences local across sign-in and restore", async () => {
    await db.settings.put({ id: "settings", selectedTheme: "Teal", daySwitchHour: 4, notificationsEnabled: false });
    const { account, syncCode } = await register("prefsuser");
    await createHabit({ ...habitValues, name: "Synced Habit" });
    await syncWithAccount(account);

    await wipeLocalDevice();
    const fresh = await connectSyncAccount("prefsuser", syncCode);
    await syncWithAccount(fresh);
    const settings = await db.settings.get("settings");
    expect(settings).toMatchObject({ selectedTheme: "Teal", daySwitchHour: 4, notificationsEnabled: false });
  });
});

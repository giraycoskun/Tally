import { beforeEach, describe, expect, it } from "vitest";
import packageJson from "../package.json";
import { db } from "../src/web/db/database";
import type { Habit, HabitEntry } from "../src/web/models/habit";
import { exportData, importData, type ExportData } from "../src/web/services/exportService";

const habitId = "11111111-1111-4111-8111-111111111111";
const entryId = "22222222-2222-4222-8222-222222222222";

function makeHabit(id: string, name = "Read"): Habit {
  return {
    id,
    name,
    icon: "book.fill",
    colorHex: "#4CAF50",
    createdAt: "2026-02-01T00:00:00.000Z",
    reminderTime: null,
    reminderTimes: [],
    reminderEnabled: false,
    frequency: "Daily",
    targetPerWeek: 7,
    dailyTarget: 1,
    sortOrder: 0,
    reminderType: "Single",
    periodicStartTime: null,
    periodicEndTime: null,
    periodicIntervalHours: 2
  };
}

function makeEntry(id: string, count: number): Omit<HabitEntry, "habitId"> {
  return {
    id,
    date: "2026-02-01T00:00:00.000Z",
    completed: count > 0,
    count
  };
}

function makeExport(id: string, entryIdentifier: string, name: string, count: number): ExportData {
  return {
    exportedAt: "2026-02-02T00:00:00.000Z",
    appVersion: "1.0.0",
    habits: [{ ...makeHabit(id, name), entries: [makeEntry(entryIdentifier, count)] }]
  };
}

describe("export import identity handling", () => {
  beforeEach(async () => {
    await db.entries.clear();
    await db.habits.clear();
    await db.settings.clear();
  });

  it("stamps exports with the shared package version", async () => {
    const data = await exportData();
    expect(data.appVersion).toBe(packageJson.version);
  });

  it("round-trips habits, ordering, history and settings into an empty database", async () => {
    const secondHabitId = "33333333-3333-4333-8333-333333333333";
    const secondEntryId = "44444444-4444-4444-8444-444444444444";
    await db.settings.put({
      id: "settings",
      selectedTheme: "Teal",
      daySwitchHour: 3,
      notificationsEnabled: false
    });
    await db.habits.add({
      ...makeHabit(habitId, "Read"),
      reminderEnabled: true,
      reminderType: "Single",
      reminderTimes: ["2026-02-01T09:30:00.000Z"],
      dailyTarget: 2,
      sortOrder: 5
    });
    await db.habits.add({
      ...makeHabit(secondHabitId, "Workout"),
      icon: "figure.run",
      colorHex: "#2196F3",
      frequency: "Weekly",
      targetPerWeek: 4,
      reminderEnabled: true,
      reminderType: "Periodic",
      periodicStartTime: "2026-02-01T08:00:00.000Z",
      periodicEndTime: "2026-02-01T20:00:00.000Z",
      periodicIntervalHours: 3,
      sortOrder: 1
    });
    await db.entries.add({ id: entryId, habitId, date: "2026-02-01T00:00:00.000Z", completed: true, count: 2 });
    await db.entries.add({ id: secondEntryId, habitId: secondHabitId, date: "2026-02-02T00:00:00.000Z", completed: true, count: 1 });

    const exported = await exportData();
    expect(exported.settings).toEqual({
      selectedTheme: "Teal",
      daySwitchHour: 3,
      notificationsEnabled: false
    });

    await db.entries.clear();
    await db.habits.clear();
    await db.settings.clear();
    await importData(JSON.parse(JSON.stringify(exported)));

    const habits = await db.habits.orderBy("sortOrder").toArray();
    expect(habits.map((habit) => [habit.id, habit.name, habit.sortOrder])).toEqual([
      [secondHabitId, "Workout", 1],
      [habitId, "Read", 5]
    ]);
    expect(habits[1]).toMatchObject({
      icon: "book.fill",
      colorHex: "#4CAF50",
      frequency: "Daily",
      targetPerWeek: 7,
      dailyTarget: 2,
      reminderEnabled: true,
      reminderType: "Single",
      reminderTimes: ["2026-02-01T09:30:00.000Z"]
    });
    expect(habits[0]).toMatchObject({
      icon: "figure.run",
      colorHex: "#2196F3",
      frequency: "Weekly",
      targetPerWeek: 4,
      reminderEnabled: true,
      reminderType: "Periodic",
      periodicIntervalHours: 3
    });
    const entries = await db.entries.toArray();
    expect(entries.sort((a, b) => a.id.localeCompare(b.id))).toEqual([
      { id: entryId, habitId, date: "2026-02-01T00:00:00.000Z", completed: true, count: 2, updatedAt: expect.any(String) },
      { id: secondEntryId, habitId: secondHabitId, date: "2026-02-02T00:00:00.000Z", completed: true, count: 1, updatedAt: expect.any(String) }
    ].sort((a, b) => a.id.localeCompare(b.id)));
    expect(await db.settings.get("settings")).toEqual({
      id: "settings",
      selectedTheme: "Teal",
      daySwitchHour: 3,
      notificationsEnabled: false
    });
  });

  it("keeps existing preferences when importing a legacy export without settings", async () => {
    await db.settings.put({
      id: "settings",
      selectedTheme: "Green",
      daySwitchHour: 1,
      notificationsEnabled: true
    });

    await importData(makeExport(habitId, entryId, "Legacy", 1));

    expect(await db.settings.get("settings")).toEqual({
      id: "settings",
      selectedTheme: "Green",
      daySwitchHour: 1,
      notificationsEnabled: true
    });
    expect((await db.habits.toArray()).map((habit) => habit.name)).toEqual(["Legacy"]);
  });

  it("rejects invalid settings without touching existing data", async () => {
    await db.settings.put({
      id: "settings",
      selectedTheme: "Orange",
      daySwitchHour: 2,
      notificationsEnabled: false
    });
    await importData(makeExport(habitId, entryId, "Read", 1));
    const base = makeExport(habitId, entryId, "Corrupt", 1);

    await expect(
      importData({ ...base, settings: { selectedTheme: "Neon", daySwitchHour: 2, notificationsEnabled: true } })
    ).rejects.toThrow(/selectedTheme/);
    await expect(
      importData({ ...base, settings: { selectedTheme: "Teal", daySwitchHour: 7, notificationsEnabled: true } })
    ).rejects.toThrow(/daySwitchHour/);
    await expect(
      importData({ ...base, settings: { selectedTheme: "Teal", daySwitchHour: 2, notificationsEnabled: "yes" } })
    ).rejects.toThrow(/notificationsEnabled/);

    expect(await db.settings.get("settings")).toEqual({
      id: "settings",
      selectedTheme: "Orange",
      daySwitchHour: 2,
      notificationsEnabled: false
    });
    expect((await db.habits.toArray()).map((habit) => habit.name)).toEqual(["Read"]);
  });

  it("matches uppercase iOS UUIDs to existing lowercase web records", async () => {
    await importData(makeExport(habitId, entryId, "Read", 1));

    await importData(makeExport(habitId.toUpperCase(), entryId.toUpperCase(), "Read Updated", 3));

    const habits = await db.habits.toArray();
    const entries = await db.entries.toArray();
    expect(habits).toHaveLength(1);
    expect(entries).toHaveLength(1);
    expect(habits[0].id).toBe(habitId);
    expect(habits[0].name).toBe("Read Updated");
    expect(entries[0].id).toBe(entryId);
    expect(entries[0].habitId).toBe(habitId);
    expect(entries[0].count).toBe(3);
  });

  it("stores new imported UUIDs in canonical lowercase form", async () => {
    await importData(makeExport(habitId.toUpperCase(), entryId.toUpperCase(), "Read", 1));

    const habit = await db.habits.get(habitId);
    const entry = await db.entries.get(entryId);
    expect(habit?.id).toBe(habitId);
    expect(entry?.id).toBe(entryId);
    expect(entry?.habitId).toBe(habitId);
  });

  it("rejects invalid imports without touching existing data", async () => {
    await importData(makeExport(habitId, entryId, "Read", 1));
    const invalidTarget = {
      exportedAt: "2026-02-02T00:00:00.000Z",
      appVersion: "1.0.0",
      habits: [{ ...makeHabit(habitId, "Corrupt"), frequency: "Weekly", targetPerWeek: 0, entries: [] }]
    };

    await expect(importData(invalidTarget)).rejects.toThrow(/targetPerWeek/);
    const habits = await db.habits.toArray();
    expect(habits).toHaveLength(1);
    expect(habits[0].name).toBe("Read");
    expect(await db.entries.count()).toBe(1);
  });

  it("rejects malformed fields and oversized collections", async () => {
    const base = makeExport(habitId, entryId, "Read", 1);
    await expect(importData({ exportedAt: "not-a-date", appVersion: "1", habits: [] })).rejects.toThrow(/exportedAt/);
    await expect(importData({ ...base, habits: [{ ...base.habits[0], frequency: "Monthly" }] })).rejects.toThrow(/frequency/);
    await expect(
      importData({
        ...base,
        habits: [{ ...base.habits[0], reminderTimes: Array.from({ length: 65 }, () => "2026-02-01T00:00:00.000Z") }]
      })
    ).rejects.toThrow(/reminderTimes/);
    expect(await db.habits.count()).toBe(0);
  });
});

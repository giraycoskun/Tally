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
  });

  it("stamps exports with the shared package version", async () => {
    const data = await exportData();
    expect(data.appVersion).toBe(packageJson.version);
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

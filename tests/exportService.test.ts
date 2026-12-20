import { beforeEach, describe, expect, it } from "vitest";
import { db } from "../src/web/db/database";
import type { Habit, HabitEntry } from "../src/web/models/habit";
import { importData, type ExportData } from "../src/web/services/exportService";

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
});

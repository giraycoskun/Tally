import { beforeEach, describe, expect, it } from "vitest";
import { db, ensureSettings, getHabitsWithEntries } from "../src/web/db/database";
import { updateSettings } from "../src/web/hooks/useLiveData";
import { createHabit, deleteHabit, ensureInitialSortOrder, reorderHabits, toggleHabitDate } from "../src/web/services/repository";
import { completionCountOn, isCompletedOn } from "../src/web/services/habitLogic";

describe("IndexedDB repository", () => {
  beforeEach(async () => {
    await db.entries.clear();
    await db.habits.clear();
    await db.settings.clear();
  });

  it("persists settings in IndexedDB", async () => {
    await updateSettings({ daySwitchHour: 3, selectedTheme: "Teal" });
    const settings = await ensureSettings();
    expect(settings.daySwitchHour).toBe(3);
    expect(settings.selectedTheme).toBe("Teal");
  });

  it("creates habits, toggles completion on and back off, and deletes cascaded entries", async () => {
    const created = await createHabit({
      name: "Hydrate",
      icon: "drop.fill",
      colorHex: "#4FC3F7",
      frequency: "Daily",
      targetPerWeek: 7,
      dailyTarget: 2,
      reminderEnabled: false,
      reminderType: "Single",
      reminderTimes: ["09:00"],
      periodicStartTime: "08:00",
      periodicEndTime: "22:00",
      periodicIntervalHours: 2
    });

    let habits = await getHabitsWithEntries();
    expect(habits).toHaveLength(1);
    expect(habits[0].name).toBe("Hydrate");

    await toggleHabitDate(habits[0], new Date(2026, 1, 5, 12), 0);
    habits = await getHabitsWithEntries();
    expect(completionCountOn(habits[0], new Date(2026, 1, 5), 0)).toBe(1);
    expect(isCompletedOn(habits[0], new Date(2026, 1, 5), 0)).toBe(false);

    await toggleHabitDate(habits[0], new Date(2026, 1, 5, 12), 0);
    habits = await getHabitsWithEntries();
    expect(isCompletedOn(habits[0], new Date(2026, 1, 5), 0)).toBe(true);

    await toggleHabitDate(habits[0], new Date(2026, 1, 5, 12), 0);
    habits = await getHabitsWithEntries();
    expect(isCompletedOn(habits[0], new Date(2026, 1, 5), 0)).toBe(false);

    await deleteHabit(created.id);
    expect(await getHabitsWithEntries()).toHaveLength(0);
    expect(await db.entries.count()).toBe(0);
  });

  it("persists explicit habit reordering and leaves normalized order intact", async () => {
    const values = {
      name: "Habit",
      icon: "book.fill",
      colorHex: "#4CAF50",
      frequency: "Daily" as const,
      targetPerWeek: 7,
      dailyTarget: 1,
      reminderEnabled: false,
      reminderType: "Single" as const,
      reminderTimes: [],
      periodicStartTime: "08:00",
      periodicEndTime: "22:00",
      periodicIntervalHours: 2
    };
    const first = await createHabit({ ...values, name: "First" });
    const second = await createHabit({ ...values, name: "Second" });
    const third = await createHabit({ ...values, name: "Third" });

    await reorderHabits([third.id, first.id, second.id]);
    await ensureInitialSortOrder();

    const habits = await getHabitsWithEntries();
    expect(habits.map((habit) => habit.id)).toEqual([third.id, first.id, second.id]);
    expect(habits.map((habit) => habit.sortOrder)).toEqual([0, 1, 2]);
  });

  it("normalizes legacy habits that share the same sort order by creation date", async () => {
    for (const [name, createdAt] of [
      ["Later", "2026-02-03T00:00:00.000Z"],
      ["Earliest", "2026-02-01T00:00:00.000Z"],
      ["Middle", "2026-02-02T00:00:00.000Z"]
    ] as const) {
      await db.habits.put({
        id: crypto.randomUUID(),
        name,
        icon: "book.fill",
        colorHex: "#4CAF50",
        createdAt,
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
      });
    }

    await ensureInitialSortOrder();

    const habits = await getHabitsWithEntries();
    expect(habits.map((habit) => habit.name)).toEqual(["Earliest", "Middle", "Later"]);
    expect(habits.map((habit) => habit.sortOrder)).toEqual([0, 1, 2]);
  });

  it("serializes overlapping toggles on an empty day into one entry", async () => {
    await createHabit({
      name: "Hydrate",
      icon: "drop.fill",
      colorHex: "#4FC3F7",
      frequency: "Daily",
      targetPerWeek: 7,
      dailyTarget: 2,
      reminderEnabled: false,
      reminderType: "Single",
      reminderTimes: [],
      periodicStartTime: "08:00",
      periodicEndTime: "22:00",
      periodicIntervalHours: 2
    });
    const [snapshot] = await getHabitsWithEntries();
    const date = new Date(2026, 1, 5, 12);

    await Promise.all([
      toggleHabitDate(snapshot, date, 0),
      toggleHabitDate(snapshot, date, 0)
    ]);

    const [habit] = await getHabitsWithEntries();
    expect(habit.entries).toHaveLength(1);
    expect(completionCountOn(habit, new Date(2026, 1, 5), 0)).toBe(2);
    expect(isCompletedOn(habit, new Date(2026, 1, 5), 0)).toBe(true);
  });

  it("serializes overlapping increments on a partially completed day", async () => {
    await createHabit({
      name: "Hydrate",
      icon: "drop.fill",
      colorHex: "#4FC3F7",
      frequency: "Daily",
      targetPerWeek: 7,
      dailyTarget: 3,
      reminderEnabled: false,
      reminderType: "Single",
      reminderTimes: [],
      periodicStartTime: "08:00",
      periodicEndTime: "22:00",
      periodicIntervalHours: 2
    });
    const date = new Date(2026, 1, 5, 12);
    const [initial] = await getHabitsWithEntries();
    await toggleHabitDate(initial, date, 0);
    const [snapshot] = await getHabitsWithEntries();

    await Promise.all([
      toggleHabitDate(snapshot, date, 0),
      toggleHabitDate(snapshot, date, 0)
    ]);

    const [habit] = await getHabitsWithEntries();
    expect(habit.entries).toHaveLength(1);
    expect(completionCountOn(habit, new Date(2026, 1, 5), 0)).toBe(3);
    expect(isCompletedOn(habit, new Date(2026, 1, 5), 0)).toBe(true);
  });
});

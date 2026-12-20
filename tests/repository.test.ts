import { beforeEach, describe, expect, it } from "vitest";
import { db, ensureSettings, getHabitsWithEntries } from "../src/web/db/database";
import { updateSettings } from "../src/web/hooks/useLiveData";
import { createHabit, deleteHabit, toggleHabitDate } from "../src/web/services/repository";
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

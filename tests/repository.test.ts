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
});

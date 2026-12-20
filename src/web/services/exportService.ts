import { db, getHabitsWithEntries } from "../db/database";
import type { Habit, HabitEntry, HabitWithEntries } from "../models/habit";

export interface ExportData {
  exportedAt: string;
  appVersion: string;
  habits: Array<Habit & { entries: Omit<HabitEntry, "habitId">[] }>;
}

export async function exportData(): Promise<ExportData> {
  const habits = await getHabitsWithEntries();
  return {
    exportedAt: new Date().toISOString(),
    appVersion: "1.0.0-web",
    habits: habits.map(({ entries, ...habit }) => ({
      ...habit,
      entries: entries.map((entry) => ({
        id: entry.id,
        date: entry.date,
        completed: entry.completed,
        count: entry.count
      }))
    }))
  };
}

export async function downloadExport() {
  const data = await exportData();
  const blob = new Blob([JSON.stringify(data, null, 2)], { type: "application/json" });
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = `tally-export-${new Date().toISOString().slice(0, 10)}.json`;
  link.click();
  URL.revokeObjectURL(url);
}

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function normalizeId(value: string): string {
  return uuidPattern.test(value) ? value.toLowerCase() : value;
}

export async function importData(data: ExportData) {
  await db.transaction("rw", db.habits, db.entries, async () => {
    const existingEntries = await db.entries.toArray();
    const entriesById = new Map(existingEntries.map((entry) => [normalizeId(entry.id), entry]));
    const existingHabits = await db.habits.toArray();
    const habitsById = new Map(existingHabits.map((habit) => [normalizeId(habit.id), habit]));

    for (const incoming of data.habits) {
      const { entries, ...habit } = incoming;
      const existingHabit = habitsById.get(normalizeId(habit.id));
      const storedHabitId = existingHabit?.id ?? normalizeId(habit.id);
      const normalizedHabit: Habit = {
        ...habit,
        id: storedHabitId,
        dailyTarget: habit.dailyTarget ?? 1,
        sortOrder: habit.sortOrder ?? (await db.habits.count()),
        reminderTimes: habit.reminderTimes ?? [],
        reminderType: habit.reminderType ?? "Single",
        periodicIntervalHours: habit.periodicIntervalHours ?? 2
      };
      const storedHabit = { ...existingHabit, ...normalizedHabit };
      await db.habits.put(storedHabit);
      habitsById.set(normalizeId(storedHabitId), storedHabit);
      for (const entry of entries ?? []) {
        const existingEntry = entriesById.get(normalizeId(entry.id));
        const storedEntryId = existingEntry?.id ?? normalizeId(entry.id);
        const storedEntry = { ...existingEntry, ...entry, id: storedEntryId, habitId: storedHabitId };
        await db.entries.put(storedEntry);
        entriesById.set(normalizeId(storedEntryId), storedEntry);
      }
    }
  });
}

export function recentActivity(habit: HabitWithEntries) {
  const completions = habit.entries
    .filter((entry) => entry.count > 0 || entry.completed)
    .sort((a, b) => new Date(b.date).getTime() - new Date(a.date).getTime())
    .slice(0, 6);
  return [{ type: "created" as const, date: habit.createdAt }, ...completions.map((entry) => ({ type: "completed" as const, date: entry.date }))];
}

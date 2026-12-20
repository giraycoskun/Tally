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

export async function importData(data: ExportData) {
  await db.transaction("rw", db.habits, db.entries, async () => {
    for (const incoming of data.habits) {
      const { entries, ...habit } = incoming;
      const existing = await db.habits.get(habit.id);
      const normalizedHabit: Habit = {
        ...habit,
        dailyTarget: habit.dailyTarget ?? 1,
        sortOrder: habit.sortOrder ?? (await db.habits.count()),
        reminderTimes: habit.reminderTimes ?? [],
        reminderType: habit.reminderType ?? "Single",
        periodicIntervalHours: habit.periodicIntervalHours ?? 2
      };
      await db.habits.put({ ...existing, ...normalizedHabit });
      for (const entry of entries ?? []) {
        await db.entries.put({ ...entry, habitId: habit.id });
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

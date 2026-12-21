import { db } from "../db/database";
import type { Habit, HabitWithEntries } from "../models/habit";
import { toggleCompletion } from "./habitLogic";
import { timeValueToIso } from "../utils/date";

export interface HabitFormValues {
  name: string;
  icon: string;
  colorHex: string;
  frequency: "Daily" | "Weekly";
  targetPerWeek: number;
  dailyTarget: number;
  reminderEnabled: boolean;
  reminderType: "Single" | "Periodic";
  reminderTimes: string[];
  periodicStartTime: string;
  periodicEndTime: string;
  periodicIntervalHours: number;
}

function sortedIsoTimes(times: string[]) {
  return [...times].sort().map(timeValueToIso);
}

export async function createHabit(values: HabitFormValues) {
  const last = await db.habits.orderBy("sortOrder").last();
  const habit: Habit = {
    id: crypto.randomUUID(),
    name: values.name.trim(),
    icon: values.icon,
    colorHex: values.colorHex,
    createdAt: new Date().toISOString(),
    reminderTime: null,
    reminderTimes: values.reminderEnabled && values.reminderType === "Single" ? sortedIsoTimes(values.reminderTimes) : [],
    reminderEnabled: values.reminderEnabled,
    frequency: values.frequency,
    targetPerWeek: values.frequency === "Weekly" ? values.targetPerWeek : 7,
    dailyTarget: values.frequency === "Daily" ? Math.max(values.dailyTarget, 1) : 1,
    sortOrder: (last?.sortOrder ?? -1) + 1,
    reminderType: values.reminderType,
    periodicStartTime: values.reminderEnabled && values.reminderType === "Periodic" ? timeValueToIso(values.periodicStartTime) : null,
    periodicEndTime: values.reminderEnabled && values.reminderType === "Periodic" ? timeValueToIso(values.periodicEndTime) : null,
    periodicIntervalHours: values.periodicIntervalHours
  };
  await db.habits.add(habit);
  return habit;
}

export async function updateHabit(habit: HabitWithEntries, values: HabitFormValues) {
  await db.habits.update(habit.id, {
    name: values.name.trim(),
    icon: values.icon,
    colorHex: values.colorHex,
    reminderTime: null,
    reminderTimes: values.reminderEnabled && values.reminderType === "Single" ? sortedIsoTimes(values.reminderTimes) : [],
    reminderEnabled: values.reminderEnabled,
    frequency: values.frequency,
    targetPerWeek: values.frequency === "Weekly" ? values.targetPerWeek : 7,
    dailyTarget: values.frequency === "Daily" ? Math.max(values.dailyTarget, 1) : 1,
    reminderType: values.reminderType,
    periodicStartTime: values.reminderEnabled && values.reminderType === "Periodic" ? timeValueToIso(values.periodicStartTime) : null,
    periodicEndTime: values.reminderEnabled && values.reminderType === "Periodic" ? timeValueToIso(values.periodicEndTime) : null,
    periodicIntervalHours: values.periodicIntervalHours
  });
}

export async function deleteHabit(id: string) {
  await db.transaction("rw", db.habits, db.entries, async () => {
    await db.entries.where("habitId").equals(id).delete();
    await db.habits.delete(id);
  });
}

export async function toggleHabitDate(habit: HabitWithEntries, date: Date, daySwitchHour: number) {
  await db.transaction("rw", db.habits, db.entries, async () => {
    const currentHabit = await db.habits.get(habit.id);
    if (!currentHabit) return;
    const entries = await db.entries.where("habitId").equals(habit.id).toArray();
    const result = toggleCompletion({ ...currentHabit, entries }, date, daySwitchHour);
    if (result.shouldCreate) {
      await db.entries.add(result.entry);
    } else {
      await db.entries.put(result.entry);
    }
  });
}

export async function ensureInitialSortOrder() {
  await db.transaction("rw", db.habits, async () => {
    const habits = await db.habits.toArray();
    if (habits.length === 0) return;
    if (new Set(habits.map((habit) => habit.sortOrder)).size > 1) return;
    const sorted = [...habits].sort((a, b) => new Date(a.createdAt).getTime() - new Date(b.createdAt).getTime());
    if (sorted.every((habit, index) => habit.sortOrder === index)) return;
    await Promise.all(sorted.map((habit, index) => db.habits.update(habit.id, { sortOrder: index })));
  });
}

export async function reorderHabits(ids: string[]) {
  await db.transaction("rw", db.habits, async () => {
    await Promise.all(ids.map((id, sortOrder) => db.habits.update(id, { sortOrder })));
  });
}

export async function resetAllData() {
  await db.transaction("rw", db.habits, db.entries, async () => {
    await db.entries.clear();
    await db.habits.clear();
  });
}

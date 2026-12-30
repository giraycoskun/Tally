import { db } from "../db/database";
import type { Habit, HabitWithEntries, SyncTombstone } from "../models/habit";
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

function normalizeId(id: string) {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id) ? id.toLowerCase() : id;
}

function tombstone(entity: SyncTombstone["entity"], recordId: string, updatedAt: string): SyncTombstone {
  const normalized = normalizeId(recordId);
  return { key: `${entity}:${normalized}`, entity, recordId: normalized, updatedAt };
}

export async function createHabit(values: HabitFormValues) {
  const last = await db.habits.orderBy("sortOrder").last();
  const now = new Date().toISOString();
  const habit: Habit = {
    id: crypto.randomUUID(),
    name: values.name.trim(),
    icon: values.icon,
    colorHex: values.colorHex,
    createdAt: now,
    updatedAt: now,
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
    updatedAt: new Date().toISOString(),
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
  const updatedAt = new Date().toISOString();
  await db.transaction("rw", db.habits, db.entries, db.syncTombstones, async () => {
    const entries = await db.entries.where("habitId").equals(id).toArray();
    const tombstones = [
      tombstone("habit", id, updatedAt),
      ...entries.map((entry) => tombstone("entry", entry.id, updatedAt))
    ];
    await db.syncTombstones.bulkPut(tombstones);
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
    const entry = { ...result.entry, updatedAt: new Date().toISOString() };
    if (result.shouldCreate) {
      await db.entries.add(entry);
    } else {
      await db.entries.put(entry);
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
    const updatedAt = new Date().toISOString();
    await Promise.all(sorted.map((habit, index) => db.habits.update(habit.id, { sortOrder: index, updatedAt })));
  });
}

export async function reorderHabits(ids: string[]) {
  await db.transaction("rw", db.habits, async () => {
    const updatedAt = new Date().toISOString();
    const habits = await db.habits.bulkGet(ids);
    await Promise.all(ids.map((id, sortOrder) => {
      const habit = habits.find((item) => item?.id === id);
      if (habit && habit.sortOrder === sortOrder) return Promise.resolve();
      return db.habits.update(id, { sortOrder, updatedAt });
    }));
  });
}

export async function resetAllData() {
  const updatedAt = new Date().toISOString();
  await db.transaction("rw", db.habits, db.entries, db.syncTombstones, async () => {
    const [habits, entries] = await Promise.all([db.habits.toArray(), db.entries.toArray()]);
    const tombstones: SyncTombstone[] = [
      ...habits.map((habit) => tombstone("habit", habit.id, updatedAt)),
      ...entries.map((entry) => tombstone("entry", entry.id, updatedAt))
    ];
    if (tombstones.length > 0) await db.syncTombstones.bulkPut(tombstones);
    await db.entries.clear();
    await db.habits.clear();
  });
}

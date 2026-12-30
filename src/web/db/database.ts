import Dexie, { type Table } from "dexie";
import type { AppSettings, DeviceProfile, Habit, HabitEntry, SyncAccount, SyncStateRecord, SyncTombstone } from "../models/habit";
import { defaultSettings } from "../models/habit";

export class TallyDatabase extends Dexie {
  habits!: Table<Habit, string>;
  entries!: Table<HabitEntry, string>;
  settings!: Table<AppSettings, string>;
  devices!: Table<DeviceProfile, string>;
  syncAccount!: Table<SyncAccount, string>;
  syncState!: Table<SyncStateRecord, string>;
  syncTombstones!: Table<SyncTombstone, string>;

  constructor() {
    super("tally-web");
    this.version(1).stores({
      habits: "id, sortOrder, createdAt",
      entries: "id, habitId, [habitId+date], date",
      settings: "id"
    });
    this.version(2).stores({
      habits: "id, sortOrder, createdAt",
      entries: "id, habitId, [habitId+date], date",
      settings: "id",
      auth: "id, username"
    });
    this.version(3).stores({
      habits: "id, sortOrder, createdAt",
      entries: "id, habitId, [habitId+date], date",
      settings: "id",
      devices: "id, deviceId",
      syncAccount: "id, username, userId"
    });
    this.version(4).stores({
      habits: "id, sortOrder, createdAt",
      entries: "id, habitId, [habitId+date], date",
      settings: "id",
      devices: "id, deviceId",
      syncAccount: "id, username, userId",
      syncState: "id",
      syncTombstones: "key, entity, updatedAt"
    });
  }
}

export const db = new TallyDatabase();

export async function ensureSettings(): Promise<AppSettings> {
  const existing = await db.settings.get("settings");
  if (existing) return existing;
  await db.settings.put(defaultSettings);
  return defaultSettings;
}

export async function getHabitsWithEntries() {
  const habits = await db.habits.orderBy("sortOrder").toArray();
  const entries = await db.entries.toArray();
  const entriesByHabit = new Map<string, HabitEntry[]>();
  for (const entry of entries) {
    const bucket = entriesByHabit.get(entry.habitId);
    if (bucket) {
      bucket.push(entry);
    } else {
      entriesByHabit.set(entry.habitId, [entry]);
    }
  }
  return habits.map((habit) => ({
    ...habit,
    entries: entriesByHabit.get(habit.id) ?? []
  }));
}

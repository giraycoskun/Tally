import { db, getHabitsWithEntries } from "../db/database";
import type { Habit, HabitEntry, HabitWithEntries, ThemeName } from "../models/habit";
import { defaultSettings } from "../models/habit";
import { themeNames } from "../theme/theme";

export interface ExportSettings {
  selectedTheme: ThemeName;
  daySwitchHour: number;
  notificationsEnabled: boolean;
}

export interface ExportData {
  exportedAt: string;
  appVersion: string;
  settings?: ExportSettings;
  habits: Array<Habit & { entries: Omit<HabitEntry, "habitId">[] }>;
}

export async function exportData(): Promise<ExportData> {
  const [habits, storedSettings] = await Promise.all([getHabitsWithEntries(), db.settings.get("settings")]);
  const stored = storedSettings ?? defaultSettings;
  return {
    exportedAt: new Date().toISOString(),
    appVersion: __APP_VERSION__,
    settings: {
      selectedTheme: stored.selectedTheme,
      daySwitchHour: stored.daySwitchHour,
      notificationsEnabled: stored.notificationsEnabled
    },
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
const isoDateTimePattern = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,9})?(?:Z|[+-]\d{2}:\d{2})$/;
const colorHexPattern = /^#[0-9a-fA-F]{3,8}$/;
const MAX_HABITS = 1000;
const MAX_ENTRIES_PER_HABIT = 50_000;
const MAX_REMINDER_TIMES = 64;

type UnknownRecord = Record<string, unknown>;

interface ValidatedEntry {
  id: string;
  date: string;
  completed: boolean;
  count: number;
}

interface ValidatedHabit {
  id: string;
  name: string;
  icon: string;
  colorHex: string;
  createdAt: string;
  reminderTime: string | null;
  reminderTimes: string[];
  reminderEnabled: boolean;
  frequency: "Daily" | "Weekly";
  targetPerWeek: number;
  dailyTarget: number;
  sortOrder?: number;
  reminderType: "Single" | "Periodic";
  periodicStartTime: string | null;
  periodicEndTime: string | null;
  periodicIntervalHours: number;
  entries: ValidatedEntry[];
}

interface ValidatedSettings {
  selectedTheme: ThemeName;
  daySwitchHour: number;
  notificationsEnabled: boolean;
}

interface ValidatedExportData {
  exportedAt: string;
  appVersion: string;
  settings?: ValidatedSettings;
  habits: ValidatedHabit[];
}

function normalizeId(value: string): string {
  return uuidPattern.test(value) ? value.toLowerCase() : value;
}

function isRecord(value: unknown): value is UnknownRecord {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function invalid(field: string, message: string): never {
  throw new Error(`Invalid export file: ${field} ${message}.`);
}

function readString(value: unknown, field: string, maxLength: number, fallback?: string): string {
  if (value === undefined || value === null) {
    if (fallback !== undefined) return fallback;
    return invalid(field, "is required");
  }
  if (typeof value !== "string") return invalid(field, "must be a string");
  const trimmed = value.trim();
  if (trimmed.length === 0 || trimmed.length > maxLength) {
    return invalid(field, `must be between 1 and ${maxLength} characters`);
  }
  return trimmed;
}

function readDate(value: unknown, field: string): string {
  if (typeof value !== "string" || !isoDateTimePattern.test(value) || Number.isNaN(Date.parse(value))) {
    return invalid(field, "must be an ISO-8601 date string");
  }
  return value;
}

function readOptionalDate(value: unknown, field: string): string | null {
  if (value === undefined || value === null) return null;
  return readDate(value, field);
}

function readInteger(value: unknown, field: string, min: number, max: number, fallback?: number): number {
  if (value === undefined || value === null) {
    if (fallback !== undefined) return fallback;
    return invalid(field, "is required");
  }
  if (typeof value !== "number" || !Number.isInteger(value) || value < min || value > max) {
    return invalid(field, `must be an integer between ${min} and ${max}`);
  }
  return value;
}

function readBoolean(value: unknown, field: string, fallback?: boolean): boolean {
  if (value === undefined || value === null) {
    if (fallback !== undefined) return fallback;
    return invalid(field, "is required");
  }
  if (typeof value !== "boolean") return invalid(field, "must be a boolean");
  return value;
}

function readEnum<T extends string>(value: unknown, field: string, allowed: readonly T[], fallback?: T): T {
  if (value === undefined || value === null) {
    if (fallback !== undefined) return fallback;
    return invalid(field, "is required");
  }
  if (typeof value !== "string" || !allowed.includes(value as T)) {
    return invalid(field, `must be one of ${allowed.join(", ")}`);
  }
  return value as T;
}

function readArray(value: unknown, field: string, maxLength: number): unknown[] {
  if (!Array.isArray(value)) return invalid(field, "must be an array");
  if (value.length > maxLength) return invalid(field, `must contain at most ${maxLength} items`);
  return value;
}

function validateEntry(value: unknown, field: string): ValidatedEntry {
  if (!isRecord(value)) invalid(field, "must be an object");
  const completed = readBoolean(value.completed, `${field}.completed`, false);
  return {
    id: readString(value.id, `${field}.id`, 128),
    date: readDate(value.date, `${field}.date`),
    completed,
    count: readInteger(value.count, `${field}.count`, 0, 1000, completed ? 1 : 0)
  };
}

function validateHabit(value: unknown, field: string): ValidatedHabit {
  if (!isRecord(value)) invalid(field, "must be an object");
  const frequency = readEnum(value.frequency, `${field}.frequency`, ["Daily", "Weekly"] as const);
  const colorHex = readString(value.colorHex, `${field}.colorHex`, 9);
  if (!colorHexPattern.test(colorHex)) invalid(`${field}.colorHex`, "must be a hex color");
  const reminderTimes = value.reminderTimes === undefined || value.reminderTimes === null
    ? []
    : readArray(value.reminderTimes, `${field}.reminderTimes`, MAX_REMINDER_TIMES).map((item, index) =>
        readDate(item, `${field}.reminderTimes[${index}]`)
      );
  const entries = value.entries === undefined || value.entries === null
    ? []
    : readArray(value.entries, `${field}.entries`, MAX_ENTRIES_PER_HABIT).map((entry, index) =>
        validateEntry(entry, `${field}.entries[${index}]`)
      );
  const rawSortOrder = value.sortOrder;
  return {
    id: readString(value.id, `${field}.id`, 128),
    name: readString(value.name, `${field}.name`, 200),
    icon: readString(value.icon, `${field}.icon`, 100),
    colorHex,
    createdAt: readDate(value.createdAt, `${field}.createdAt`),
    reminderTime: readOptionalDate(value.reminderTime, `${field}.reminderTime`),
    reminderTimes,
    reminderEnabled: readBoolean(value.reminderEnabled, `${field}.reminderEnabled`, false),
    frequency,
    targetPerWeek: readInteger(value.targetPerWeek, `${field}.targetPerWeek`, 1, 7, frequency === "Daily" ? 7 : undefined),
    dailyTarget: readInteger(value.dailyTarget, `${field}.dailyTarget`, 1, 24, 1),
    sortOrder: rawSortOrder === undefined || rawSortOrder === null
      ? undefined
      : readInteger(rawSortOrder, `${field}.sortOrder`, 0, 1_000_000),
    reminderType: readEnum(value.reminderType, `${field}.reminderType`, ["Single", "Periodic"] as const, "Single"),
    periodicStartTime: readOptionalDate(value.periodicStartTime, `${field}.periodicStartTime`),
    periodicEndTime: readOptionalDate(value.periodicEndTime, `${field}.periodicEndTime`),
    periodicIntervalHours: readInteger(value.periodicIntervalHours, `${field}.periodicIntervalHours`, 1, 24, 2),
    entries
  };
}

function validateSettings(value: unknown): ValidatedSettings {
  if (!isRecord(value)) invalid("settings", "must be an object");
  return {
    selectedTheme: readEnum(value.selectedTheme, "settings.selectedTheme", themeNames),
    daySwitchHour: readInteger(value.daySwitchHour, "settings.daySwitchHour", 0, 6),
    notificationsEnabled: readBoolean(value.notificationsEnabled, "settings.notificationsEnabled")
  };
}

export function validateExportData(value: unknown): ValidatedExportData {
  if (!isRecord(value)) invalid("root", "must be a JSON object");
  const habits = readArray(value.habits, "habits", MAX_HABITS).map((habit, index) => validateHabit(habit, `habits[${index}]`));
  const settings = value.settings === undefined || value.settings === null
    ? undefined
    : validateSettings(value.settings);
  return {
    exportedAt: readDate(value.exportedAt, "exportedAt"),
    appVersion: readString(value.appVersion, "appVersion", 64, "unknown"),
    settings,
    habits
  };
}

export async function importData(data: unknown) {
  const validated = validateExportData(data);
  await db.transaction("rw", db.habits, db.entries, db.settings, db.syncTombstones, async () => {
    const importedAt = new Date().toISOString();
    const existingEntries = await db.entries.toArray();
    const entriesById = new Map(existingEntries.map((entry) => [normalizeId(entry.id), entry]));
    const existingHabits = await db.habits.toArray();
    const habitsById = new Map(existingHabits.map((habit) => [normalizeId(habit.id), habit]));

    for (const incoming of validated.habits) {
      const { entries, ...habit } = incoming;
      const existingHabit = habitsById.get(normalizeId(habit.id));
      const storedHabitId = existingHabit?.id ?? normalizeId(habit.id);
      const normalizedHabit: Habit = {
        ...habit,
        id: storedHabitId,
        sortOrder: habit.sortOrder ?? (await db.habits.count())
      };
      const storedHabit = { ...existingHabit, ...normalizedHabit, updatedAt: importedAt };
      await db.habits.put(storedHabit);
      habitsById.set(normalizeId(storedHabitId), storedHabit);
      await db.syncTombstones.delete(`habit:${normalizeId(storedHabitId)}`);
      for (const entry of entries) {
        const existingEntry = entriesById.get(normalizeId(entry.id));
        const storedEntryId = existingEntry?.id ?? normalizeId(entry.id);
        const storedEntry = { ...existingEntry, ...entry, id: storedEntryId, habitId: storedHabitId, updatedAt: importedAt };
        await db.entries.put(storedEntry);
        entriesById.set(normalizeId(storedEntryId), storedEntry);
        await db.syncTombstones.delete(`entry:${normalizeId(storedEntryId)}`);
      }
    }

    if (validated.settings) {
      const existingSettings = (await db.settings.get("settings")) ?? defaultSettings;
      await db.settings.put({ ...existingSettings, ...validated.settings, id: "settings" });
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

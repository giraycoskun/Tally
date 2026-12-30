import { db } from "../db/database";
import type { Habit, HabitEntry, SyncAccount, SyncStateRecord, SyncTombstone } from "../models/habit";
import { authFetch, ensureDeviceProfile, SyncAuthError } from "./syncAuthService";

export interface SyncHabitData {
  id: string;
  name: string;
  icon: string;
  colorHex: string;
  createdAt: string;
  frequency: "Daily" | "Weekly";
  targetPerWeek: number;
  dailyTarget: number;
  sortOrder: number;
  reminderEnabled: boolean;
  reminderType: "Single" | "Periodic";
  reminderTime: string | null;
  reminderTimes: string[];
  periodicStartTime: string | null;
  periodicEndTime: string | null;
  periodicIntervalHours: number;
}

export interface SyncEntryData {
  id: string;
  habitId: string;
  date: string;
  completed: boolean;
  count: number;
}

export interface SyncHabitRecord {
  id: string;
  updatedAt: string;
  deleted: boolean;
  data: SyncHabitData | null;
}

export interface SyncEntryRecord {
  id: string;
  updatedAt: string;
  deleted: boolean;
  data: SyncEntryData | null;
}

export interface SyncResponse {
  revision: number;
  serverTime?: string;
  applied?: number;
  conflicts?: number;
  changes: {
    habits: SyncHabitRecord[];
    entries: SyncEntryRecord[];
  };
}

export interface SyncSummary {
  revision: number;
  applied: number;
  conflicts: number;
  lastSyncedAt: string;
}

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export class SyncAccountMismatchError extends Error {
  readonly code = "account_mismatch";

  constructor(
    readonly existingUserId: string,
    readonly accountUserId: string
  ) {
    super("Local data belongs to a different sync account.");
    this.name = "SyncAccountMismatchError";
  }
}

function nowIso() {
  return new Date().toISOString();
}

function normalizeId(id: string): string {
  return uuidPattern.test(id) ? id.toLowerCase() : id;
}

function tombstoneKey(entity: SyncTombstone["entity"], recordId: string): string {
  return `${entity}:${normalizeId(recordId)}`;
}

export function makeTombstones(
  records: Array<{ entity: SyncTombstone["entity"]; recordId: string }>,
  updatedAt = nowIso()
): SyncTombstone[] {
  return records.map(({ entity, recordId }) => {
    const normalized = normalizeId(recordId);
    return {
      key: `${entity}:${normalized}`,
      entity,
      recordId: normalized,
      updatedAt
    };
  });
}

export function habitVersion(habit: Pick<Habit, "updatedAt" | "createdAt">): string {
  return habit.updatedAt ?? habit.createdAt;
}

export function entryVersion(entry: Pick<HabitEntry, "updatedAt" | "date">): string {
  return entry.updatedAt ?? entry.date;
}

function toHabitData(habit: Habit): SyncHabitData {
  return {
    id: normalizeId(habit.id),
    name: habit.name,
    icon: habit.icon,
    colorHex: habit.colorHex,
    createdAt: habit.createdAt,
    frequency: habit.frequency,
    targetPerWeek: habit.targetPerWeek,
    dailyTarget: habit.dailyTarget,
    sortOrder: habit.sortOrder,
    reminderEnabled: habit.reminderEnabled,
    reminderType: habit.reminderType,
    reminderTime: habit.reminderTime ?? null,
    reminderTimes: habit.reminderTimes ?? [],
    periodicStartTime: habit.periodicStartTime ?? null,
    periodicEndTime: habit.periodicEndTime ?? null,
    periodicIntervalHours: habit.periodicIntervalHours
  };
}

function toEntryData(entry: HabitEntry): SyncEntryData {
  return {
    id: normalizeId(entry.id),
    habitId: normalizeId(entry.habitId),
    date: entry.date,
    completed: entry.completed,
    count: entry.count
  };
}

function habitFromData(data: SyncHabitData, updatedAt: string, idOverride?: string): Habit {
  return {
    id: idOverride ?? normalizeId(data.id),
    name: data.name,
    icon: data.icon,
    colorHex: data.colorHex,
    createdAt: data.createdAt,
    frequency: data.frequency,
    targetPerWeek: data.targetPerWeek,
    dailyTarget: data.dailyTarget,
    sortOrder: data.sortOrder,
    reminderEnabled: data.reminderEnabled,
    reminderType: data.reminderType,
    reminderTime: data.reminderTime,
    reminderTimes: data.reminderTimes,
    periodicStartTime: data.periodicStartTime,
    periodicEndTime: data.periodicEndTime,
    periodicIntervalHours: data.periodicIntervalHours,
    updatedAt
  };
}

function entryFromData(data: SyncEntryData, updatedAt: string, idOverride?: string, habitIdOverride?: string): HabitEntry {
  return {
    id: idOverride ?? normalizeId(data.id),
    habitId: habitIdOverride ?? normalizeId(data.habitId),
    date: data.date,
    completed: data.completed,
    count: data.count,
    updatedAt
  };
}

function latestVersion(...versions: Array<string | null | undefined>): string | null {
  let latest: string | null = null;
  let latestTime = -Infinity;
  for (const version of versions) {
    if (!version) continue;
    const time = Date.parse(version);
    if (!Number.isNaN(time) && time > latestTime) {
      latestTime = time;
      latest = version;
    }
  }
  return latest;
}

function localIsNewer(localVersion: string | null, remoteUpdatedAt: string): boolean {
  if (!localVersion) return false;
  return Date.parse(localVersion) > Date.parse(remoteUpdatedAt);
}

let syncQueue: Promise<void> = Promise.resolve();

function runExclusive<T>(task: () => Promise<T>): Promise<T> {
  const run = syncQueue.then(task, task);
  syncQueue = run.then(
    () => undefined,
    () => undefined
  );
  return run;
}

interface PushedChanges {
  habits: SyncHabitRecord[];
  entries: SyncEntryRecord[];
  tombstones: SyncTombstone[];
}

async function buildChanges(state: SyncStateRecord | undefined): Promise<PushedChanges> {
  const [habits, entries, storedTombstones] = await Promise.all([
    db.habits.toArray(),
    db.entries.toArray(),
    db.syncTombstones.toArray()
  ]);
  const snapshotHabits = state?.habits ?? {};
  const snapshotEntries = state?.entries ?? {};
  const tombstones = [...storedTombstones];
  const tombstoneKeys = new Set(tombstones.map((item) => item.key));

  const habitIds = new Set(habits.map((habit) => normalizeId(habit.id)));
  const entryIds = new Set(entries.map((entry) => normalizeId(entry.id)));
  const habitRecords: SyncHabitRecord[] = [];
  const entryRecords: SyncEntryRecord[] = [];

  for (const habit of habits) {
    const id = normalizeId(habit.id);
    const updatedAt = habitVersion(habit);
    if (snapshotHabits[id] !== updatedAt) {
      habitRecords.push({ id, updatedAt, deleted: false, data: toHabitData(habit) });
    }
  }
  for (const entry of entries) {
    const id = normalizeId(entry.id);
    const updatedAt = entryVersion(entry);
    if (snapshotEntries[id] !== updatedAt) {
      entryRecords.push({ id, updatedAt, deleted: false, data: toEntryData(entry) });
    }
  }

  const fallbackAt = nowIso();
  for (const id of Object.keys(snapshotHabits)) {
    const key = tombstoneKey("habit", id);
    if (!habitIds.has(id) && !tombstoneKeys.has(key)) {
      const fallback: SyncTombstone = { key, entity: "habit", recordId: id, updatedAt: fallbackAt };
      tombstones.push(fallback);
      tombstoneKeys.add(key);
    }
  }
  for (const id of Object.keys(snapshotEntries)) {
    const key = tombstoneKey("entry", id);
    if (!entryIds.has(id) && !tombstoneKeys.has(key)) {
      const fallback: SyncTombstone = { key, entity: "entry", recordId: id, updatedAt: fallbackAt };
      tombstones.push(fallback);
      tombstoneKeys.add(key);
    }
  }

  for (const tombstone of tombstones) {
    const record = {
      id: normalizeId(tombstone.recordId),
      updatedAt: tombstone.updatedAt,
      deleted: true,
      data: null
    };
    if (tombstone.entity === "habit") {
      habitRecords.push(record);
    } else {
      entryRecords.push(record);
    }
  }

  return { habits: habitRecords, entries: entryRecords, tombstones };
}

function validateResponse(value: unknown): SyncResponse {
  if (!value || typeof value !== "object") throw new Error("Sync server returned an invalid response.");
  const candidate = value as Partial<SyncResponse>;
  if (typeof candidate.revision !== "number" || !candidate.changes || typeof candidate.changes !== "object") {
    throw new Error("Sync server returned an invalid response.");
  }
  if (!Array.isArray(candidate.changes.habits) || !Array.isArray(candidate.changes.entries)) {
    throw new Error("Sync server returned an invalid response.");
  }
  return candidate as SyncResponse;
}

async function applyResponse(
  response: SyncResponse,
  baseState: SyncStateRecord | undefined,
  account: SyncAccount,
  pushedTombstones: SyncTombstone[],
  syncedAt: string
): Promise<void> {
  await db.transaction("rw", db.habits, db.entries, db.syncTombstones, db.syncState, async () => {
    const habits = await db.habits.toArray();
    const entries = await db.entries.toArray();
    const storedTombstones = await db.syncTombstones.toArray();
    const habitsById = new Map(habits.map((habit) => [normalizeId(habit.id), habit]));
    const entriesById = new Map(entries.map((entry) => [normalizeId(entry.id), entry]));
    const tombstonesByKey = new Map(storedTombstones.map((item) => [item.key, item]));
    const snapshotHabits: Record<string, string> = { ...(baseState?.habits ?? {}) };
    const snapshotEntries: Record<string, string> = { ...(baseState?.entries ?? {}) };

    const removeTombstone = async (key: string, maxUpdatedAt?: string) => {
      const existing = tombstonesByKey.get(key);
      if (!existing) return;
      if (maxUpdatedAt && Date.parse(existing.updatedAt) > Date.parse(maxUpdatedAt)) return;
      tombstonesByKey.delete(key);
      await db.syncTombstones.delete(key);
    };

    for (const record of response.changes.habits) {
      const id = normalizeId(record.id);
      const existing = habitsById.get(id);
      const localTombstone = tombstonesByKey.get(tombstoneKey("habit", id));
      const localVersion = latestVersion(existing ? habitVersion(existing) : null, localTombstone?.updatedAt);
      if (localIsNewer(localVersion, record.updatedAt)) {
        continue;
      }

      if (record.deleted) {
        if (existing) {
          const relatedEntries = [...entriesById.entries()].filter(([, entry]) => normalizeId(entry.habitId) === id);
          for (const [entryId, entry] of relatedEntries) {
            await db.entries.delete(entry.id);
            entriesById.delete(entryId);
            delete snapshotEntries[entryId];
            await removeTombstone(tombstoneKey("entry", entryId), record.updatedAt);
          }
          await db.habits.delete(existing.id);
          habitsById.delete(id);
        }
        await removeTombstone(tombstoneKey("habit", id), record.updatedAt);
        delete snapshotHabits[id];
        continue;
      }

      if (!record.data) continue;
      const storedHabit = habitFromData(record.data, record.updatedAt, existing?.id);
      await db.habits.put(storedHabit);
      habitsById.set(id, storedHabit);
      await removeTombstone(tombstoneKey("habit", id));
      snapshotHabits[id] = record.updatedAt;
    }

    for (const record of response.changes.entries) {
      const id = normalizeId(record.id);
      const existing = entriesById.get(id);
      const localTombstone = tombstonesByKey.get(tombstoneKey("entry", id));
      const localVersion = latestVersion(existing ? entryVersion(existing) : null, localTombstone?.updatedAt);
      if (localIsNewer(localVersion, record.updatedAt)) {
        continue;
      }

      if (record.deleted) {
        if (existing) {
          await db.entries.delete(existing.id);
          entriesById.delete(id);
        }
        await removeTombstone(tombstoneKey("entry", id), record.updatedAt);
        delete snapshotEntries[id];
        continue;
      }

      if (!record.data) continue;
      const habitId = normalizeId(record.data.habitId);
      const localHabit = habitsById.get(habitId);
      if (!localHabit) {
        if (existing) {
          await db.entries.delete(existing.id);
          entriesById.delete(id);
        }
        delete snapshotEntries[id];
        continue;
      }
      const storedEntry = entryFromData(record.data, record.updatedAt, existing?.id, localHabit.id);
      await db.entries.put(storedEntry);
      entriesById.set(id, storedEntry);
      await removeTombstone(tombstoneKey("entry", id));
      snapshotEntries[id] = record.updatedAt;
    }

    for (const pushed of pushedTombstones) {
      await removeTombstone(pushed.key, pushed.updatedAt);
    }

    await db.syncState.put({
      id: "state",
      userId: account.userId,
      cursor: response.revision,
      habits: snapshotHabits,
      entries: snapshotEntries,
      lastSyncedAt: syncedAt
    });
  });
}

export async function syncWithAccount(account: SyncAccount): Promise<SyncSummary> {
  return runExclusive(async () => {
    const existingState = await db.syncState.get("state");
    if (existingState && existingState.userId !== account.userId) {
      throw new SyncAccountMismatchError(existingState.userId, account.userId);
    }
    const device = await ensureDeviceProfile();
    const changes = await buildChanges(existingState);
    let raw: unknown;
    try {
      raw = await authFetch(
        "/api/sync",
        {
          method: "POST",
          body: JSON.stringify({
            since: existingState?.cursor ?? 0,
            deviceId: device.deviceId,
            changes: { habits: changes.habits, entries: changes.entries }
          })
        },
        account.sessionToken
      );
    } catch (error) {
      if (error instanceof SyncAuthError && error.status === 401) {
        throw new SyncAuthError("Your sync session has expired. Sign in again.", 401, "authentication_failed");
      }
      throw error;
    }
    const response = validateResponse(raw);
    const syncedAt = nowIso();
    await applyResponse(response, existingState, account, changes.tombstones, syncedAt);
    return {
      revision: response.revision,
      applied: response.applied ?? 0,
      conflicts: response.conflicts ?? 0,
      lastSyncedAt: syncedAt
    };
  });
}

export async function replaceLocalDataWithAccount(account: SyncAccount): Promise<SyncSummary> {
  return runExclusive(async () => {
    const device = await ensureDeviceProfile();
    let raw: unknown;
    try {
      raw = await authFetch(
        "/api/sync",
        {
          method: "POST",
          body: JSON.stringify({
            since: 0,
            deviceId: device.deviceId,
            changes: { habits: [], entries: [] }
          })
        },
        account.sessionToken
      );
    } catch (error) {
      if (error instanceof SyncAuthError && error.status === 401) {
        throw new SyncAuthError("Your sync session has expired. Sign in again.", 401, "authentication_failed");
      }
      throw error;
    }
    const response = validateResponse(raw);
    const syncedAt = nowIso();
    const snapshotHabits: Record<string, string> = {};
    const snapshotEntries: Record<string, string> = {};

    await db.transaction("rw", db.habits, db.entries, db.syncTombstones, db.syncState, async () => {
      await db.entries.clear();
      await db.habits.clear();
      await db.syncTombstones.clear();

      const liveHabits = new Map<string, Habit>();
      for (const record of response.changes.habits) {
        if (record.deleted || !record.data) continue;
        const id = normalizeId(record.id);
        const storedHabit = habitFromData(record.data, record.updatedAt, id);
        await db.habits.put(storedHabit);
        liveHabits.set(id, storedHabit);
        snapshotHabits[id] = record.updatedAt;
      }

      for (const record of response.changes.entries) {
        if (record.deleted || !record.data) continue;
        const habitId = normalizeId(record.data.habitId);
        const habit = liveHabits.get(habitId);
        if (!habit) continue;
        const id = normalizeId(record.id);
        const storedEntry = entryFromData(record.data, record.updatedAt, id, habit.id);
        await db.entries.put(storedEntry);
        snapshotEntries[id] = record.updatedAt;
      }

      await db.syncState.put({
        id: "state",
        userId: account.userId,
        cursor: response.revision,
        habits: snapshotHabits,
        entries: snapshotEntries,
        lastSyncedAt: syncedAt
      });
    });

    return {
      revision: response.revision,
      applied: response.applied ?? 0,
      conflicts: response.conflicts ?? 0,
      lastSyncedAt: syncedAt
    };
  });
}

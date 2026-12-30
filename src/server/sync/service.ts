import type { DatabaseHandle } from "../db/sqlite.js";
import type { SyncBody, SyncEntryRecord, SyncHabitRecord } from "./schemas.js";

export interface SyncResponseRecord<T> {
  id: string;
  updatedAt: string;
  deleted: boolean;
  data: T | null;
}

export interface SyncResponse {
  revision: number;
  serverTime: string;
  applied: number;
  conflicts: number;
  changes: {
    habits: SyncResponseRecord<SyncHabitRecord["data"]>[];
    entries: SyncResponseRecord<SyncEntryRecord["data"]>[];
  };
}

interface StoredRow {
  id: string;
  updated_at: string;
  updated_by: string;
  deleted: number;
  data: string | null;
  revision: number;
}

interface IncomingRecord<T> {
  id: string;
  updatedAt: string;
  deleted: boolean;
  data: T | null;
}

function serializeData(data: unknown): string | null {
  if (data === null || data === undefined) return null;
  return JSON.stringify(data);
}

function compareVersions(
  incomingUpdatedAt: string,
  incomingDeviceId: string,
  stored: StoredRow | undefined
): number {
  if (!stored) return 1;
  const incomingTime = Date.parse(incomingUpdatedAt);
  const storedTime = Date.parse(stored.updated_at);
  if (incomingTime !== storedTime) return incomingTime > storedTime ? 1 : -1;
  if (incomingDeviceId !== stored.updated_by) {
    return incomingDeviceId > stored.updated_by ? 1 : -1;
  }
  return 0;
}

function toResponseRecord<T>(row: StoredRow): SyncResponseRecord<T> {
  const deleted = row.deleted === 1;
  return {
    id: row.id,
    updatedAt: row.updated_at,
    deleted,
    data: deleted || row.data === null ? null : (JSON.parse(row.data) as T)
  };
}

export async function syncRecords(database: DatabaseHandle, userId: string, body: SyncBody): Promise<SyncResponse> {
  const serverTime = new Date().toISOString();
  return database.db.transaction().execute(async (trx) => {
    const stateRow = await trx
      .selectFrom("sync_state")
      .select("revision")
      .where("user_id", "=", userId)
      .executeTakeFirst();
    const currentRevision = stateRow?.revision ?? 0;
    const effectiveSince = body.since > currentRevision ? 0 : body.since;

    const existingHabits = await trx
      .selectFrom("sync_habits")
      .selectAll()
      .where("user_id", "=", userId)
      .execute();
    const existingEntries = await trx
      .selectFrom("sync_entries")
      .selectAll()
      .where("user_id", "=", userId)
      .execute();

    const habitsById = new Map<string, StoredRow>(existingHabits.map((row) => [row.id, row]));
    const entriesById = new Map<string, StoredRow>(existingEntries.map((row) => [row.id, row]));

    const appliedHabits = new Map<string, StoredRow>();
    const appliedEntries = new Map<string, StoredRow>();
    let appliedCount = 0;
    let conflicts = 0;

    const process = <T>(
      incoming: IncomingRecord<T>,
      storedById: Map<string, StoredRow>,
      applied: Map<string, StoredRow>
    ) => {
      const stored = storedById.get(incoming.id);
      const dataString = incoming.deleted ? null : serializeData(incoming.data);
      const deletedValue = incoming.deleted ? 1 : 0;
      const sameContent =
        stored !== undefined &&
        stored.deleted === deletedValue &&
        (stored.data ?? null) === dataString;

      if (sameContent && stored) {
        // Identical retransmission: keep the stored metadata, no revision bump.
        return;
      }

      const comparison = compareVersions(incoming.updatedAt, body.deviceId, stored);
      if (comparison < 0) {
        if (stored) conflicts += 1;
        return;
      }

      const nextRow: StoredRow = {
        id: incoming.id,
        updated_at: incoming.updatedAt,
        updated_by: body.deviceId,
        deleted: deletedValue,
        data: dataString,
        revision: 0
      };
      applied.set(incoming.id, nextRow);
      storedById.set(incoming.id, nextRow);
      appliedCount += 1;
    };

    for (const record of body.changes.habits) {
      process(record, habitsById, appliedHabits);
    }
    for (const record of body.changes.entries) {
      process(record, entriesById, appliedEntries);
    }

    let revision = currentRevision;
    if (appliedCount > 0) {
      revision = currentRevision + 1;
      if (stateRow) {
        await trx.updateTable("sync_state").set({ revision }).where("user_id", "=", userId).execute();
      } else {
        await trx.insertInto("sync_state").values({ user_id: userId, revision }).execute();
      }

      const upsertHabit = async (row: StoredRow) => {
        const storedRow = { ...row, revision };
        await trx
          .insertInto("sync_habits")
          .values({
            user_id: userId,
            id: storedRow.id,
            updated_at: storedRow.updated_at,
            updated_by: storedRow.updated_by,
            deleted: storedRow.deleted,
            data: storedRow.data,
            revision
          })
          .onConflict((oc) =>
            oc.columns(["user_id", "id"]).doUpdateSet({
              updated_at: storedRow.updated_at,
              updated_by: storedRow.updated_by,
              deleted: storedRow.deleted,
              data: storedRow.data,
              revision
            })
          )
          .execute();
        storedRow.revision = revision;
      };

      const upsertEntry = async (row: StoredRow) => {
        const storedRow = { ...row, revision };
        await trx
          .insertInto("sync_entries")
          .values({
            user_id: userId,
            id: storedRow.id,
            updated_at: storedRow.updated_at,
            updated_by: storedRow.updated_by,
            deleted: storedRow.deleted,
            data: storedRow.data,
            revision
          })
          .onConflict((oc) =>
            oc.columns(["user_id", "id"]).doUpdateSet({
              updated_at: storedRow.updated_at,
              updated_by: storedRow.updated_by,
              deleted: storedRow.deleted,
              data: storedRow.data,
              revision
            })
          )
          .execute();
        storedRow.revision = revision;
      };

      for (const row of appliedHabits.values()) await upsertHabit(row);
      for (const row of appliedEntries.values()) await upsertEntry(row);
    }

    const changedHabits = await trx
      .selectFrom("sync_habits")
      .selectAll()
      .where("user_id", "=", userId)
      .where("revision", ">", effectiveSince)
      .orderBy("revision")
      .orderBy("id")
      .execute();
    const changedEntries = await trx
      .selectFrom("sync_entries")
      .selectAll()
      .where("user_id", "=", userId)
      .where("revision", ">", effectiveSince)
      .orderBy("revision")
      .orderBy("id")
      .execute();

    const responseHabits = new Map<string, StoredRow>();
    for (const row of changedHabits) responseHabits.set(row.id, row);
    for (const record of body.changes.habits) {
      if (!responseHabits.has(record.id)) {
        const row = habitsById.get(record.id);
        if (row) responseHabits.set(record.id, row);
      }
    }

    const responseEntries = new Map<string, StoredRow>();
    for (const row of changedEntries) responseEntries.set(row.id, row);
    for (const record of body.changes.entries) {
      if (!responseEntries.has(record.id)) {
        const row = entriesById.get(record.id);
        if (row) responseEntries.set(record.id, row);
      }
    }

    return {
      revision,
      serverTime,
      applied: appliedCount,
      conflicts,
      changes: {
        habits: [...responseHabits.values()].map((row) => toResponseRecord<SyncHabitRecord["data"]>(row)),
        entries: [...responseEntries.values()].map((row) => toResponseRecord<SyncEntryRecord["data"]>(row))
      }
    };
  });
}

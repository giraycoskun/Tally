import { z } from "zod";

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const isoDatePattern = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,9})?(?:Z|[+-]\d{2}:\d{2})$/;
const colorHexPattern = /^#[0-9a-fA-F]{3,8}$/;

export function normalizeSyncId(value: string): string {
  const trimmed = value.trim();
  return uuidPattern.test(trimmed) ? trimmed.toLowerCase() : trimmed;
}

const syncId = z.string().trim().min(1).max(128).transform(normalizeSyncId);

const isoDate = z
  .string()
  .regex(isoDatePattern, "Must be an ISO-8601 date")
  .refine((value) => !Number.isNaN(Date.parse(value)), "Invalid date")
  .transform((value) => new Date(value).toISOString());

const optionalIsoDate = isoDate.optional().nullable().transform((value) => value ?? null);

export const habitDataSchema = z.object({
  id: syncId,
  name: z.string().trim().min(1).max(200),
  icon: z.string().trim().min(1).max(100),
  colorHex: z.string().regex(colorHexPattern, "Must be a hex color"),
  createdAt: isoDate,
  frequency: z.enum(["Daily", "Weekly"]),
  targetPerWeek: z.number().int().min(1).max(7),
  dailyTarget: z.number().int().min(1).max(24),
  sortOrder: z.number().int().min(0).max(1_000_000),
  reminderEnabled: z.boolean(),
  reminderType: z.enum(["Single", "Periodic"]),
  reminderTime: optionalIsoDate,
  reminderTimes: z.array(isoDate).max(64),
  periodicStartTime: optionalIsoDate,
  periodicEndTime: optionalIsoDate,
  periodicIntervalHours: z.number().int().min(1).max(24)
});

export const entryDataSchema = z.object({
  id: syncId,
  habitId: syncId,
  date: isoDate,
  completed: z.boolean(),
  count: z.number().int().min(0).max(1000)
});

function recordSchema<T extends z.ZodTypeAny>(dataSchema: T) {
  return z
    .object({
      id: syncId,
      updatedAt: isoDate,
      deleted: z.boolean(),
      data: dataSchema.nullable().optional()
    })
    .superRefine((record, ctx) => {
      if (!record.deleted && !record.data) {
        ctx.addIssue({ code: "custom", message: "Active records require data", path: ["data"] });
        return;
      }
      const dataId = record.data ? (record.data as { id?: string }).id : undefined;
      if (record.data && dataId !== record.id) {
        ctx.addIssue({ code: "custom", message: "Record id must match data.id", path: ["data", "id"] });
      }
    })
    .transform((record) => ({
      id: record.id,
      updatedAt: record.updatedAt,
      deleted: record.deleted,
      data: record.deleted ? null : record.data!
    }));
}

export const habitRecordSchema = recordSchema(habitDataSchema);
export const entryRecordSchema = recordSchema(entryDataSchema);

export const syncBodySchema = z.object({
  since: z.number().int().min(0),
  deviceId: z.string().uuid().transform((value) => value.toLowerCase()),
  changes: z.object({
    habits: z.array(habitRecordSchema).max(1000).default([]),
    entries: z.array(entryRecordSchema).max(50_000).default([])
  })
});

export type SyncHabitData = z.output<typeof habitDataSchema>;
export type SyncEntryData = z.output<typeof entryDataSchema>;
export type SyncHabitRecord = z.output<typeof habitRecordSchema>;
export type SyncEntryRecord = z.output<typeof entryRecordSchema>;
export type SyncBody = z.output<typeof syncBodySchema>;

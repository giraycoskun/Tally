# Data model

Tally keeps one habit contract across TypeScript and Swift. Field names align in JSON export so data can move between the PWA and the native iOS app.

## Web models (TypeScript)

Defined in `src/web/models/habit.ts`:

```ts
export type HabitFrequency = "Daily" | "Weekly";
export type ReminderType = "Single" | "Periodic";
export type ThemeName = "Purple" | "Blue" | "Green" | "Orange" | "Teal";

export interface Habit {
  id: string;
  name: string;
  icon: string;
  colorHex: string;
  createdAt: string;
  reminderTime?: string | null;
  reminderTimes: string[];
  reminderEnabled: boolean;
  frequency: HabitFrequency;
  targetPerWeek: number;
  dailyTarget: number;
  sortOrder: number;
  reminderType: ReminderType;
  periodicStartTime?: string | null;
  periodicEndTime?: string | null;
  periodicIntervalHours: number;
  updatedAt?: string;
}

export interface HabitEntry {
  id: string;
  habitId: string;
  date: string;
  completed: boolean;
  count: number;
  updatedAt?: string;
}
```

- `HabitWithEntries` extends `Habit` with `entries: HabitEntry[]` when data is loaded through `getHabitsWithEntries()`.
- `AppSettings` is a single record with `id: "settings"`, `selectedTheme`, `daySwitchHour` (0 to 6) and `notificationsEnabled`. Defaults live in `defaultSettings`.
- `DeviceProfile` is a local record with `id: "device"`, a generated UUID `deviceId`, display `name` and `createdAt`.
- `SyncAccount` is a local record with `id: "sync"`, `username`, `userId`, `sessionId`, `sessionToken`, `expiresAt` and `connectedAt`.
- `SyncStateRecord` is a local sync watermark with `id: "state"`, account `userId`, server `cursor`, reconciled `habits`/`entries` timestamp snapshots and `lastSyncedAt`.
- `SyncTombstone` records explicit local deletions with `key` (`"habit:<id>"` or `"entry:<id>"`), `entity`, `recordId` and `updatedAt`.
- `habitIcons` lists the available SF Symbol-style icon keys (22 options). `habitColors` lists 12 habit color hex values.

### Field semantics

| Field | Meaning |
| --- | --- |
| `id` | UUID for habits and entries; web stores canonical lowercase UUIDs during import |
| `createdAt` / `date` | ISO-8601 timestamps. Entry dates are stored as local-day markers at noon or parsed local-day values |
| `frequency` | `Daily` or `Weekly` |
| `dailyTarget` | Daily completion target, clamped to at least 1 when used |
| `targetPerWeek` | Weekly target, 1 to 7 in exports; UI offers 1 to 6 |
| `sortOrder` | Display order; lower values first; sequential 0-based after reorder |
| `reminderEnabled` | Whether the habit has an active reminder plan |
| `reminderType` | `Single` daily times or `Periodic` interval within a start/end window |
| `reminderTime` | Legacy single-time field, kept nullable for compatibility |
| `reminderTimes` | Sorted array of time-of-day ISO timestamps used for `Single` reminders |
| `periodicStartTime` / `periodicEndTime` | Time-of-day ISO timestamps bounding a periodic reminder window |
| `periodicIntervalHours` | Hours between periodic reminders, validated 1 to 24 |
| `count` / `completed` | Completion state; positive count wins, otherwise `completed` maps to count 1 |
| `updatedAt` | Local mutation timestamp used for sync last-writer-wins; optional for legacy records and absent from export JSON |

### Icon keys

`checkmark.circle`, `star.fill`, `heart.fill`, `book.fill`, `figure.run`, `drop.fill`, `moon.fill`, `sun.max.fill`, `brain.head.profile`, `dumbbell.fill`, `fork.knife`, `cup.and.saucer.fill`, `bed.double.fill`, `pencil`, `music.note`, `gamecontroller.fill`, `leaf.fill`, `pills.fill`, `cross.case.fill`, `creditcard.fill`, `figure.cooldown`, `drop.triangle`.

`SymbolIcon` maps these keys to Lucide icons on the web; iOS uses SF Symbols with the same names.

## iOS models (SwiftData)

Defined in `ios/Tally/Core/Habit.swift` and `ios/Tally/Core/HabitEntry.swift`.

### `Habit`

Fields stored in SwiftData:

- `id: UUID`, `name`, `icon`, `colorHex`
- `createdAt: Date`
- `frequency: HabitFrequency` (`.daily` / `.weekly`), `targetPerWeek`, `dailyTarget`
- `sortOrder: Int`
- Reminder configuration: `reminderEnabled`, `reminderType` (`.single` / `.periodic`), `reminderTime: Date?`, `reminderTimes: [Date]`, `periodicStartTime: Date?`, `periodicEndTime: Date?`, `periodicIntervalHours: Int`
- Relationship to `entries: [HabitEntry]` with cascade delete

Computed behavior mirrors the web services:

- `currentStreak`, `longestStreak`, `completionRate(at:)`, `completionsThisWeek`, `weeklyProgress`, `isWeeklyGoalMet`, `totalCompletions`
- `completionCount(on:)`, `completionProgress(on:)`, `isCompletedOn(date:)`, `entries`-based day indexing helpers
- `toggleCompletion(for:context:)` mutates or creates the day's entry and saves through SwiftData
- Effective dates always pass through `DateService.shared` so the day boundary setting applies consistently

### `HabitEntry`

- `id: UUID`, `date: Date`, `completed: Bool`, `count: Int`
- `updatedAt: Date?` local mutation timestamp used for sync (optional for existing stores)
- `habit` relationship back to `Habit`

`Habit.updatedAt` is also an optional `Date?`; newly created objects stamp it at creation and syncable mutations update it. iOS stores sync state and tombstones in Application Support `Tally/sync-state.json` and stores the sync account/session token in the Keychain.

## Sync record format and data boundaries

The sync wire format mirrors the shared habit/entry fields under a record envelope:

```json
{
  "id": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
  "updatedAt": "2026-12-30T10:00:00.000Z",
  "deleted": false,
  "data": { "id": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", "name": "Read" }
}
```

- Active records carry `data`; deleted records are tombstones with `deleted: true` and `data: null` or omitted.
- `updatedAt` is normalized to ISO UTC milliseconds on the server; iOS truncates dates to milliseconds before comparison and upload so repeated syncs stabilize.
- UUID ids are normalized lowercase on the server so web and iOS reference the same row regardless of UUID string casing.
- Merge is last-writer-wins per record by `updatedAt`, then device id tie-break; see [Sync server](sync-server.md).

| Data | Synced | Storage |
| --- | --- | --- |
| Habit fields, ordering and reminder configuration | Yes | Habit/entry records on the server and local stores |
| Habit entries (completion history) | Yes | Entry records with tombstones for deletion |
| Theme, day boundary, notifications toggle | No | Web `settings` table / iOS `UserDefaults`; device-only |
| Notification permission, delivered notifications/inbox, widget placement | No | OS/app state; device-managed |
| Sync account, session token, device profile, cursor/snapshot/tombstones | No | Web IndexedDB `syncAccount`/`devices`/`syncState`/`syncTombstones`; iOS Keychain + `sync-state.json` |

## Shared JSON export format

Both clients export an `ExportData` object:

```json
{
  "exportedAt": "2026-12-21T09:00:00.000Z",
  "appVersion": "1.4.1",
  "settings": {
    "selectedTheme": "Teal",
    "daySwitchHour": 3,
    "notificationsEnabled": true
  },
  "notificationHistory": [
    {
      "id": "55555555-5555-4555-8555-555555555555",
      "notificationIdentifier": "11111111-1111-4111-8111-111111111111-single-0",
      "habitId": "11111111-1111-4111-8111-111111111111",
      "title": "Time for Read",
      "body": "Don't break the chain!",
      "deliveredAt": "2026-12-20T09:30:00.000Z",
      "readAt": "2026-12-20T09:31:00.000Z"
    }
  ],
  "habits": [
    {
      "id": "11111111-1111-4111-8111-111111111111",
      "name": "Read 20 pages",
      "icon": "book.fill",
      "colorHex": "#4CAF50",
      "createdAt": "2026-02-01T09:30:00.000Z",
      "frequency": "Daily",
      "targetPerWeek": 7,
      "dailyTarget": 1,
      "sortOrder": 0,
      "reminderEnabled": false,
      "reminderType": "Single",
      "reminderTime": null,
      "reminderTimes": [],
      "periodicStartTime": null,
      "periodicEndTime": null,
      "periodicIntervalHours": 2,
      "entries": [
        {
          "id": "22222222-2222-4222-8222-222222222222",
          "date": "2026-02-01T12:00:00.000Z",
          "completed": true,
          "count": 1
        }
      ]
    }
  ]
}
```

### Compatibility rules

- **Dates:** exported dates are ISO-8601 strings. The web validator accepts fractional seconds and offsets (`Z` or `±HH:MM`). iOS decoders accept both plain ISO-8601 dates (`2026-02-07T12:00:00Z`) and web fractional-second timestamps (`2026-02-07T12:00:00.000Z`).
- **Identifiers:** iOS UUIDs are often uppercase strings in JSON; web import normalizes UUIDs to lowercase and matches existing records case-insensitively. New web records store lowercase canonical UUIDs.
- **Missing `sortOrder`:** iOS tracks `hasExplicitSortOrder` separately from a decoded default of `0`. Web import treats missing or null `sortOrder` as "append using current habit count". Both approaches preserve order for legacy exports.
- **Explicit `sortOrder: 0`:** treated as a real value by both clients, so imported ordering can move an existing habit to the first position.
- **Legacy `reminderTime`:** kept in the schema for compatibility; new reminder plans use `reminderTimes` or periodic start/end/interval fields.
- **`appVersion`:** web exports use the shared `package.json` version via `__APP_VERSION__`; iOS exports use `AppVersion.version` from the app bundle. Validation accepts older versions such as `1.0.0` and `1.0.0-web`.
- **Optional `settings`:** newer exports include `{ selectedTheme, daySwitchHour, notificationsEnabled }` so a reinstall restores theme, day boundary and the reminders toggle. Older exports omit it; importing them leaves the receiving device's preferences untouched. Imports that include settings replace the stored values.
- **iOS-only `notificationHistory`:** iOS exports the device's recent reminder inbox (up to 100 records) with unread/read state. Import merges records into the local inbox without clearing existing history or marking already-read items unread. Older exports without the field leave history untouched. Web ignores the field because the PWA has no reminder inbox.
- **Device-only data is not exported:** web sync accounts, device profiles, session tokens and sync state stay on the originating device. Reminder permission, iOS delivered notifications in Notification Center, the iOS notification authorization state, and widget placement are system state that cannot be transferred in JSON.
- **Sync and import interaction:** importing JSON stamps imported habits and entries with the current timestamp and clears matching local tombstones so manual imports are pushed on the next sync. Sync never overwrites manual export/import support and never syncs device settings.


### Validation limits

Both clients validate imports before applying changes. The web implementation is the canonical reference in `src/web/services/exportService.ts`; iOS mirrors the same bounds in `ios/Tally/Core/ExportService.swift`.

| Rule | Limit |
| --- | --- |
| Habits per export | 1,000 |
| Entries per habit | 50,000 |
| Reminder times per habit | 64 |
| Id length | 128 characters |
| Name length | 200 characters |
| Icon length | 100 characters |
| Color | Hex color (`#` plus 3 to 8 hex digits on web validation) |
| Weekly target | 1 to 7; non-positive values rejected by iOS validation |
| Daily target | 1 to 24 |
| Periodic interval hours | 1 to 24; non-positive values rejected by iOS validation |
| `sortOrder` | 0 to 1,000,000 |
| Entry count | 0 to 1,000 in web validation; iOS rejects counts above 1,000 |
| `settings.daySwitchHour` | 0 to 6 |
| `settings.selectedTheme` | One of `Purple`, `Blue`, `Green`, `Orange`, `Teal` |
| `notificationHistory` (iOS) | At most 100 records; UUID ids, notification id up to 200 characters, title up to 200, body up to 2,000 |

### Import behavior

- **Web (`importData`)** validates the entire document first, then merges in one transaction. Habits and entries with matching ids are updated; new records are inserted. Optional settings replace stored preferences in the same transaction; legacy exports without settings leave them unchanged. No existing data is touched when validation fails.
- **iOS (`applyImport`)** validates the document, merges existing habits by UUID, inserts new habits and entries with matching ids, saves the SwiftData context, restores optional preferences and merges notification history, and returns the combined habit list so Settings can reschedule reminders. Reminders disabled in imported habits are cancelled after import. Legacy exports without settings or notification history leave those stores untouched.
- **iOS export preparation:** exporting reconciles queued widget toggles into SwiftData first so recent Home Screen widget actions are included in the JSON file.
- **iOS restore limits:** importing requests notification permission when reminders are enabled, permission is still undetermined and at least one restored habit has reminders. Reminders are rescheduled afterward; if permission is denied, the Notifications tab links to iOS Settings. Widget placement must be re-added by the user after reinstall.

### Reset behavior

- Web `resetAllData()` clears habits and entries from IndexedDB, leaving settings intact.
- iOS Reset All Data deletes all SwiftData habits (cascading entries), cancels all pending notifications and removes temporary export files.

## Shared reminder representation

- **Single** reminders use `reminderTimes`: an array of ISO time-of-day dates (timezone is local display context; iOS extracts hour and minute).
- **Periodic** reminders use `periodicStartTime`, `periodicEndTime` and `periodicIntervalHours`. iOS computes inclusive reminder hours from start hour to end hour stepping by interval; web displays the formatted window.
- Reminder settings round-trip through JSON, even though web browsers cannot schedule durable background notifications.

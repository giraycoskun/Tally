# Native iOS

The native client lives in `ios/` and is a SwiftUI app for iOS 17+ backed by SwiftData. It shares the habit model, behavioral rules, themes, JSON export format and optional account sync protocol with the web PWA. Local data stays on device until the user connects a sync account in Settings.

![Tally iOS home screen](assets/ios-home.png)

![Tally iOS statistics](assets/ios-stats.png)

## Source layout

| Path | Responsibility |
| --- | --- |
| `ios/project.yml` | XcodeGen project definition; generates the committed `Tally.xcodeproj` |
| `ios/Version.xcconfig` | Shared marketing version and build number |
| `ios/Shared/` | `ThemeColor`, `Color(hex:)`, `TallyAppGroup` resolution and the widget snapshot model/store compiled into both app and widget |
| `ios/Tally/App/TallyApp.swift` | App entry point, SwiftData container, notification delegate registration, activation sync, reminder refresh and widget snapshot publish |
| `ios/Tally/App/AppRouter.swift` | Shared tab selection and habit deep-link navigation path |
| `ios/Tally/App/MainTabView.swift` | Tab shell (Habits, Statistics, Notifications, Settings), theme/tab-bar appearance, unread badge, day-boundary timer, DEBUG sample data, theme/day-boundary snapshot publishes |
| `ios/Tally/Core/Habit.swift` | SwiftData `Habit` model, enums and computed habit logic |
| `ios/Tally/Core/HabitEntry.swift` | SwiftData `HabitEntry` model |
| `ios/Tally/Core/DateService.swift` | Configurable day boundary and effective-day date helpers (also compiled into the widget) |
| `ios/Tally/Core/NotificationService.swift` | Local notification planning, scheduling, cancellation, foreground delivery, tap routing and message copy |
| `ios/Tally/Core/NotificationInbox.swift` | Codable notification history, delivery deduplication, unread state and local persistence |
| `ios/Tally/Core/ExportService.swift` | JSON export/import, validation, merge and temp file management |
| `ios/Tally/Core/SyncModels.swift` | Codable sync DTOs, ISO date coding, server URL normalization and ID normalization |
| `ios/Tally/Core/SyncStateStore.swift` | Keychain account store, device identity, local sync snapshot/cursor and tombstones |
| `ios/Tally/Core/SyncService.swift` | Keychain session lifecycle, `POST /api/sync` replication, conflict guards, account mismatch and replacement |
| `ios/Tally/Core/WidgetSnapshotPublisher.swift` | Projects SwiftData into the shared snapshot, replays queued widget toggles and reloads widget timelines |
| `ios/Tally/Core/AppVersion.swift` | Reads marketing version and build number from the bundle |
| `ios/Tally/Design/AppTheme.swift` | `ThemeManager` and `AppTheme` helpers over `ThemeColor` |
| `ios/Tally/Design/ContributionGridView.swift` | Responsive contribution grid with tappable days |
| `ios/Tally/Features/Habits/` | `HabitListView`, `AddHabitView`, `EditHabitView`, `HabitDetailView` |
| `ios/Tally/Features/Statistics/StatisticsView.swift` | Overview cards, weekly chart, rankings and overall activity |
| `ios/Tally/Features/Notifications/NotificationsView.swift` | Notification history inbox, permission guidance, unread rows and empty state |
| `ios/Tally/Features/Settings/SettingsView.swift` | Theme, day boundary, reminders, notification history link, Sync account section/forms, export/import, about, feedback and reset |
| `ios/Tally/Resources/` | Asset catalog and Info.plist |
| `ios/TallyWidgets/` | WidgetKit extension target: bundle, timeline provider, layout configuration intent, toggle AppIntent, snapshot preview, section and grid views |
| `ios/TallyTests/`, `ios/TallyUITests/` | Swift Testing unit tests and XCUITest UI tests |
| `ios/altstore.json`, `ios/altstore/` | AltSource-compatible source JSON consumed by SideStore, icon and screenshots |
| `ios/scripts/` | Changelog extractor, AltSource updater and sideload ad-hoc signing helper |

There are no third-party Swift packages. The app target uses bundle id `giraycoskun.dev.Tally`; the widget extension uses `giraycoskun.dev.Tally.Widgets` and embeds in `Tally.app/PlugIns/TallyWidgets.appex`. Both target iOS 17.0 and Swift 5 language mode. The generated Xcode project is committed so the app opens without XcodeGen; run `xcodegen generate` inside `ios/` after changing `project.yml` or adding files.

## App lifecycle and state

- `TallyApp` creates a SwiftData `ModelContainer` for `Habit` and `HabitEntry`. When launched with `--uitesting`, it uses an in-memory store so UI tests start clean.
- `TallyApp` configures `NotificationService.shared` with the SwiftData main context, registers the habit reminder category and sets the service as the `UNUserNotificationCenter` delegate before the scene is created. On launch and whenever the scene becomes active, it syncs delivered notifications into `NotificationInbox`, clears only the app icon badge (delivered notifications stay in Notification Center), reconciles queued widget toggles into SwiftData (or publishes the widget snapshot when none are queued), calls `NotificationService.shared.scheduleSmartReminders(for:)` on all fetched habits, then calls `SyncService.shared.syncIfConnected(context:)` so a connected account pulls/pushes in the background. Unconnected installs make no network request.
- `MainTabView` hosts four tabs (`Habits`, `Statistics`, `Notifications`, `Settings`), applies tab bar colors from the active theme, shows the inbox unread count as a tab badge, schedules a timer for the next day boundary, and re-renders tabs by changing a refresh id when the scene becomes active, the theme changes or the day boundary changes. `AppRouter.shared` owns the selected tab and the Habits navigation path so notification taps can open a habit directly. Its `.task` reconciles pending widget toggles before seeding sample data and publishing the snapshot. Theme and day-boundary changes republish the widget snapshot; the boundary timer also publishes when it fires.
- Debug builds seed deterministic sample habits once on launch (`seededSampleData_v1` in `UserDefaults`) unless `--uitesting` is passed or habits already exist, then publish the widget snapshot. Release builds skip seeding.

## SwiftData models and habit logic

`Habit` and `HabitEntry` mirror the web model described in [Data model](data-model.md):

- `Habit` stores name, icon, color hex, creation date, optional `updatedAt` sync timestamp, frequency, targets, `sortOrder`, reminder configuration and a cascade-delete relationship to entries. `HabitEntry` also stores optional `updatedAt`. Syncable mutations stamp these timestamps; legacy objects without a value fall back to `createdAt`/`date`.
- `Habit` computed properties implement current/longest streak, completion rate, weekly progress, weekly goal state, total completions, day counts, progress and effective-day completion checks.
- `Habit.makeDayIndex()` builds a day lookup and completed-day set in one pass for contribution grids, recent activity and statistics.
- `toggleCompletion(for:context:)` mutates the matching day's entry or creates one. `completeOnce(for:context:)` applies one non-toggling completion step for notification actions: daily multi-count habits advance one count up to their target, weekly habits record today once, and an already-completed habit is a no-op. Views call `modelContext.save()` after modifications so SwiftData persists immediately.
- `DateService.shared` reads `daySwitchHour` from `UserDefaults` (default 0) and applies the effective-day rule everywhere: dates at exact midnight are day markers and are not shifted again; dates before the switch hour belong to the previous day. Weeks start on Sunday.

## Reminders

`NotificationService.shared` uses `UserNotifications` and `DateComponents` calendar triggers:

- **Single reminders:** `effectiveReminderTimes` sorted local times, using identifiers `<habitUUID>-single-<index>`.
- **Periodic reminders:** `periodicReminderHours(startHour:endHour:intervalHours:)` produces inclusive hours from start to end stepping by `max(interval, 1)`, using identifiers `<habitUUID>-periodic-<index>`. Non-positive intervals terminate safely.
- **Completed-today behavior:** if a habit is already complete today, `plannedReminders(for:now:)` schedules its next reminders for the following day with non-repeating triggers; otherwise it schedules repeating calendar triggers.
- **Request content:** each scheduled notification carries the habit UUID in `userInfo["habitId"]` and the `TALLY_HABIT_REMINDER` category, which registers a `TALLY_MARK_DONE` **Mark Done** action; legacy delivered notifications without that key are matched by the UUID prefix of the request identifier.
- **Permission and toggles:** `requestPermission()` requests alert, badge and sound authorization. `NotificationService.isRemindersEnabled` mirrors the `notificationsEnabled` `UserDefaults` key (default true). `syncReminderState(for:)` cancels reminders when disabled and schedules when enabled.
- **Cancellation and scheduling:** `removePendingReminders(for:)` removes pending requests synchronously by the known base, single and periodic identifiers (indices 0 through 63) before rescheduling, capped at 64 requests per habit. Avoiding the old asynchronous pending-request sweep removes the race that could delete newly scheduled reminders and preserves delivered notifications in Notification Center. `cancelReminder(forHabitId:)` removes pending and delivered requests for a disabled or deleted habit; `cancelAllReminders()` removes pending requests for the global toggle; `resetAllNotifications()` clears pending and delivered requests, the app icon badge and the inbox.
- **Scheduling sweep:** `scheduleSmartReminders(for:)` calls `syncReminderState` for every habit, so re-enabling reminders, returning to the app or importing JSON also cancels reminders that became disabled.
- **Foreground delivery and opening:** `UNUserNotificationCenterDelegate` handles `willPresent` by recording the delivery in `NotificationInbox` and returning `[.banner, .list, .sound]`, so reminders stay visible while Tally is open. `didReceive` records the notification and marks it read when opened or handled by **Mark Done**. Default taps route through `AppRouter` to the matching habit (or the Notifications tab when no habit id is present). **Mark Done** looks up the habit by UUID, calls `completeOnce(for:context:)`, saves SwiftData, reschedules reminders and republishes the widget snapshot without opening the app; it can also run after iOS launches Tally in the background when the app was terminated.
- **History sync:** `syncDeliveredNotifications()` imports notifications still present in iOS Notification Center when Tally launches or becomes active. `NotificationInbox` persists up to 100 newest records under `notificationHistory_v1`, deduplicates repeated observations of the same request within 60 seconds, and keeps unread/read state across launches.
- **Messages:** single reminders use streak/completion-rate messaging; periodic reminders choose a first-of-day, progress-check or completed-today message.

Reminders on the web cannot match durable background scheduling. The shared habit model preserves reminder configuration so JSON exports move plans between clients. Local notifications do not wake Tally when delivered, so a delivery cleared from Notification Center before Tally opens cannot be added to history; choosing **Mark Done** does launch the app in the background to process the action. Simulator verification covers scheduling, banners, the Mark Done quick action, history and tap routing; sound, haptics, lock-screen behavior and Focus interactions require a physical device. The app does not use APNs.

## Home Screen widget

`TallyWidgets` is a WidgetKit extension embedded in `Tally.app/PlugIns/TallyWidgets.appex`. It exposes one configurable widget, **Tally Today** (`kind = TallyTodayWidget`), in `systemSmall`, `systemMedium` and `systemLarge`. `TallyWidgetConfigurationIntent` (`WidgetConfigurationIntent`) offers a **Layout** parameter with **Today Section** (default) and **Square Grid**:

- **Small:** a "Today" header with the date, a partial gradient completion ring (`completed/total`), the last 7 days strip with today outlined, and an action pill for the first unfinished habit (or an "All done today" pill when everything is complete). The pill completes one step, so multi-count daily habits advance one count at a time and the pill moves to the next unfinished habit after the widget reloads. When weekly habits exist, small switches to two compact stacked section cards: **Today** with its gradient ring and a compact next-habit pill (daily-first, falling back to weekly), and **This week** with the weekly progress ring and up to two weekly-only habit rows with toggles (plus a `+N more` line when needed). The Square Grid layout swaps the sections for a seven-week activity heatmap while keeping the action pill.
- **Medium:** Today Section shows two compact section cards when weekly habits exist — **Today** with daily habit rows and **This week** with weekly-only rows, each with its partial gradient ring and check buttons. Without weekly habits it keeps the summary on the left and up to three leading habit rows plus a `+N more habits` row on the right. Square Grid shows the seven-week activity heatmap on the left and the habit rows with check buttons on the right.
- **Large:** Today Section shows the Today card (ring, 7-day strip, daily habit rows) beside the **This week** card (aggregate weekly completion ring, weekly-only 7-day strip, weekly-only habit rows and goal count) when weekly habits exist, or the Today card alone otherwise. Square Grid shows a larger heatmap with a Less/More legend plus the full habit list with check buttons.
- **This week section:** appears in Today Section on small, medium and large widgets whenever the snapshot contains weekly habits. It contains only weekly habits, uses the same section card styling as Today, and its ring tracks aggregate weekly progress (`min(weekCount, targetPerWeek)` summed across weekly habits over summed weekly targets) while rows show `x/y this week` and turn green once a goal is met. Weekly habits are excluded from Today's rows when the weekly section is shown; the Today ring still reports Tally's overall completed/total count.
- **Empty state:** when the snapshot is missing or has no habits, the widget shows "No habits yet / Open Tally to add one" instead of stale or fabricated data.
- **Interactive:** buttons use `Button(intent:)` with `TallyWidgetToggleIntent` (`AppIntent`, `isDiscoverable = false`), which runs in the widget extension process without opening Tally. Tapping elsewhere on the widget opens Tally's default Habits screen. Gallery previews use `TallyWidgetSnapshot.preview()`.

### Data flow and updates

- `WidgetSnapshotPublisher` fetches habits sorted by `sortOrder`/`createdAt` and writes `widget-snapshot.json` to the App Group container through `TallyWidgetStore`. The snapshot stores version, generation time, `daySwitchHour`, `themeRaw`, 49 effective-day keys (seven weeks) ending today and per-habit daily counts normalized like `Habit` (`count > 0 ? count : completed ? 1 : 0`).
- `TallyWidgetSnapshot.widgetData(at:)` evaluates the snapshot with `DateService` and the snapshot's explicit `daySwitchHour`. It computes Today completion (daily count >= target; weekly count > 0), partial gradient ring progress (`completed/total`), weekly totals from keys in the current week, seven-day strips for all habits and weekly habits, and seven Sunday-start week columns for the activity grid (including future-day flags in the current week). If the clock moves behind the snapshot, it keeps showing the snapshot's last day.
- The `AppIntentTimelineProvider` emits entries for now and the next day boundary with `.atEnd`, preserving the configured layout, so the widget rolls over at the configured switch hour even if the app has not been opened. The app calls `WidgetCenter.shared.reloadTimelines(ofKind:)` after every publish: habit toggle/add/edit/delete, reorder, import, reset, theme change, day-boundary change, foreground activation and the in-app day timer.
- **Widget taps:** `TallyWidgetToggleIntent` calls `TallyWidgetToggleService.toggle(habitID:)`, which loads the shared snapshot, applies `TallyWidgetSnapshot.toggling(habitID:at:)` with the same completion rules as `Habit.toggleCompletion` (shifting a stale seven-week window to the current display day when needed, and expanding a legacy seven-day snapshot), saves the snapshot and appends a `TallyWidgetPendingToggle`. WidgetKit reloads the timeline after the intent completes, so the widget shows the new state immediately without opening the app. The same toggle buttons are available in the Today Section and Square Grid layouts.
- **Reconciliation:** on launch and whenever the scene becomes active, `WidgetSnapshotPublisher.reconcilePendingToggles(context:)` replays queued toggles in tap order through `Habit.toggleCompletion(for:context:)` on their recorded day keys, then publishes a fresh snapshot without pending operations. Both `TallyApp.refreshScheduledReminders()` and `MainTabView.task` reconcile before publishing; `--uitesting` runs skip widget snapshot reads and writes.
- **App Group resolution:** both targets declare `group.giraycoskun.dev.Tally` in entitlements and `TallyAppGroupIdentifier`/`ALTAppGroups` in Info.plist. `TallyAppGroup` checks candidates in deterministic order: canonical group, derived groups from `ALTAppGroups` and provisioning-profile App Groups (shortest then lexicographic), then unrelated groups, accepting the first with a non-nil `containerURL(forSecurityApplicationGroupIdentifier:)`. The widget also reads the containing app's Info.plist and `embedded.mobileprovision`, covering SideStore's team-suffixed group recorded in the profile and `ALTAppGroups` written by AltStore-compatible signing. If no group is granted, snapshot writes are skipped and the widget shows its empty state. LiveContainer guest apps do not apply guest entitlements and cannot register app extensions, so the widget requires a direct SideStore, AltStore or iloader install.

## Export and import

`ExportService.shared` operates on Codable `ExportData`, `ExportableHabit`, `ExportableHabitEntry`, `ExportSettings` and `ExportableNotificationRecord` structures matching the web JSON format, plus iOS preferences and notification inbox history:

- **Dates:** ISO-8601 encoding; the decoder accepts both plain timestamps (`2026-02-07T12:00:00Z`) and web fractional-second timestamps.
- **Sort order compatibility:** `ExportableHabit` records `hasExplicitSortOrder` separately from the decoded `sortOrder` default of `0`. Missing sort order appends imported habits; explicit values (including 0) are applied to new and existing habits.
- **Preferences and history:** exports include `settings` (`selectedTheme`, `daySwitchHour`, `notificationsEnabled`) and `notificationHistory` copied from `UserDefaults` / `NotificationInbox`. Imports restore present settings and merge history into `NotificationInbox`, preserving existing read state and deduplicating records. Legacy exports omit both fields and leave the receiving device untouched.
- **Validation:** rejects invalid root/export dates, more than 1,000 habits, more than 50,000 entries per habit, malformed ids, names/icons, colors, invalid booleans/integers, non-positive weekly targets or periodic intervals, invalid reminder types, more than 64 reminder times, invalid dates and invalid identifier bounds. Periodic reminders with reminders enabled require valid start and end times. Settings must use a known theme and `daySwitchHour` 0–6; notification history is capped at 100 records with bounded strings, valid UUIDs and dates.
- **Merge:** `applyImport(_:to:context:defaults:inbox:)` matches existing habits by UUID, updates matching fields and entries, stamps imported habits/entries with the current `updatedAt`, inserts new habits and entries, clears matching local sync tombstones, saves the context, applies settings and merges notification history, and returns the combined habit list (existing plus inserted). `SettingsView` republishes the widget snapshot and calls `restoreRemindersAfterImport`, which requests notification permission when restored reminders need it and authorization is still undetermined, then schedules reminders. Imported settings stay device-local and are not synced.
- **Export preparation:** Settings reconciles queued widget toggles with `WidgetSnapshotPublisher.reconcilePendingToggles` before reading habits, so recent widget taps are included in the file.
- **Files:** exports are written to the temporary directory as `tally-export-YYYY-MM-DD.json` and shared with `UIActivityViewController`. `removeExportFile` and `removeAllExportFiles` only delete files with the `tally-export-` prefix and `.json` extension.

## Account sync and restore

Sync is optional and only runs after the user connects an account from Settings. Ordinary local use, JSON export/import and offline tracking work without signing in.

- **Connection:** Settings → Sync offers **Create Sync Account** and **Sign In to Sync Account** (or **Connect Existing Account** on the web). The iOS sheet asks for the server base URL, username and, when signing in, the sync code. Creating an account displays the one-time sync code in an alert with a Copy button. The server URL is persisted for convenience; production servers should use HTTPS, while `http://127.0.0.1` is allowed for local simulator testing via `NSAllowsLocalNetworking`.
- **Storage:** `SyncService` stores the account and session token in the iOS Keychain (`KeychainSyncAccountStore`) and records an install marker in `UserDefaults`. On a fresh reinstall the marker is absent, so the app ignores/deletes any stale Keychain item and requires signing in again; after sign-in the same account restores data from the server.
- **Local sync state:** `SyncStateStore` writes `Library/Application Support/Tally/sync-state.json` with the account `userId`, server cursor, reconciled timestamp snapshots for habits/entries and pending tombstones. Deleting a habit records tombstones for it and its entries; Reset All Data records tombstones for all records. iOS truncates sync timestamps to milliseconds so repeated syncs against the server's ISO precision are stable.
- **Replication:** `SyncService.syncNow(context:)` builds a delta of records whose `updatedAt` differs from the last reconciled snapshot plus tombstones, calls `POST /api/sync`, then applies returned changes in one SwiftData save. Local edits newer than a server record are preserved and pushed next time; server tombstones delete local records and cascade entries; live records beating a local tombstone remove the tombstone. `WidgetSnapshotPublisher.publish` and reminder scheduling run after sync. Append-only notification history stays device-local.
- **First connection / conflicts / offline:** first sync merges local data with any existing server data instead of clearing either side. Conflicts resolve on the server by latest `updatedAt` with device-id tie-break; losing pushes return the winning record. Offline failures keep all local data/tombstones for retry.
- **Account isolation:** if local sync state belongs to a different `userId` than the signed-in account, sync pauses with `requiresAccountReplacement`. Choosing **Replace Local Data with Account Data** is explicit and destructive only to local habits/entries; device settings and permissions remain. Account data on the server is not touched before confirmation.
- **Disconnect:** Settings → Sync → **Disconnect This Device** revokes the session when the server is reachable; a `401` is treated as already disconnected. If the server is unreachable, the app offers **Disconnect Locally** instead. Local habit data stays on device either way.
- **Device-only state:** theme, day boundary, reminders toggle, notification permission, delivered notifications/inbox, widget placement, account/session and sync cursor/tombstones are never uploaded. Habit reminder configuration travels with the habit, so restored devices reschedule reminders if notifications are permitted. Permission requests remain device-managed; enabling reminders or importing habits can ask the user on the new device.
- **Fresh reinstall restore:** uninstall removes the app's SwiftData store and the install marker. Reinstall, open Settings → Sync → **Sign In to Sync Account**, enter the server URL, username and sync code, then open Habits. All synced habits and completion history are pulled; JSON export/import remains available as a separate backup path.
- **Reset while connected:** the confirmation message explains that synced habits/history are also deleted from the account on the next sync.

## Screens and user flows

### Habits tab (`HabitListView`)

- Last 7 Days strip and Today panel with completion count and horizontal quick-complete buttons.
- Habit cards linked to `HabitDetailView` with compact contribution grid and quick completion.
- Drag-and-drop ordering via `.onDrag` with an `NSItemProvider` containing the habit UUID and `.onDrop` with `HabitDropDelegate`. Dropping persists sequential `sortOrder` through `persistSortOrder`.
- `ensureInitialSortOrder` normalizes legacy habits whose sort orders are not unique (all equal) by sorting on `createdAt`, skips saving when already sequential, and runs on appear and when habit ids or sort orders change.
- Toolbar add button opens `AddHabitView`.

### Add and Edit habit

`AddHabitView` and `EditHabitView` share the same form surface:

- Name, icon grid, color grid, Daily/Weekly segmented frequency with daily target slider (1 to 12) or weekly target slider (1 to 6).
- Reminder toggle, Single/Periodic segmented control, multiple reminder times for Single, start/end times and interval slider (1 to 6) for Periodic.
- Live preview row.
- Add computes `sortOrder` from the current maximum plus one, inserts into SwiftData and schedules permission/reminder when enabled.
- Edit mutates the `@Bindable` habit, saves and reschedules on save; disabling reminders explicitly cancels them.

### Habit detail (`HabitDetailView`)

- Hero with icon, frequency pill, creation date and complete button showing daily progress (`x/target`) or weekly state.
- Weekly progress bar for weekly habits.
- Six stat cards (day/week streak, longest streak, completion rate, total completions, last 7 days, last 4 weeks).
- Swift Charts behavior curve with ideal, actual, projected series, current point, 66-day marker and current strength label.
- Reminder summary, tappable contribution grid (past and current days), recent activity (creation plus up to six completed entries), edit sheet and delete confirmation.
- Completing or toggling today syncs reminder state; delete cancels the habit's reminders and cascades entries.

### Statistics (`StatisticsView`)

- Six overview cards: Today, Total Completions, Avg. Completion, 4W Avg, Best Streak, Consistency 30d.
- This Week Swift Charts area/line chart with daily goal reference.
- Habit rankings sorted by completion rate.
- Overall Activity grid across all habits.

### Notifications tab (`NotificationsView`)

- Dedicated fourth tab with a bell icon and an unread-count badge, plus a Notification History row in Settings.
- Permission/status card for reminders turned off, notifications blocked in iOS Settings, or permission not yet requested (with Allow Notifications action). When allowed, the page shows history grouped by day.
- Each row displays the real title, body, delivery time, habit icon/color, an unread `New` pill and an `Open <habit>` action. Tapping marks the row read and opens the matching habit detail; deleted habits remain as `Habit removed`.
- `Mark All Read` clears unread state; an empty state explains how reminders reach the page, and a footer notes that history is local and only includes deliveries iOS has made available to Tally.

### Settings (`SettingsView`)

- Theme color picker with five palettes.
- Day Starts At picker (midnight through 6 AM).
- Enable Reminders toggle with permission request and scheduling/cancellation, plus Notification History button with unread count.
- Sync section: connected status, username, server URL, last synced time, status/result message, Sync Now button, account replacement prompt when needed, error message, Disconnect This Device (with local fallback), or Create/Sign In account buttons when disconnected; explains what is synced vs device-only.
- Export as JSON share sheet and Import from JSON file picker with confirmation, validation errors and post-import reminder rescheduling.
- About: app version (`AppVersion.version`), habit count and total entries.
- Feedback mailto and App Store links.
- Reset All Data alert that records sync tombstones, deletes habits, saves, cancels reminders, clears notification history and removes temporary export files. The alert explains when connected sync will propagate the deletion.

## Themes

`ThemeColor` in `ios/Tally/Design/AppTheme.swift` defines the same seven color values per palette as the web app (`surfaceBackground`, `darkColor`, `cardBackground`, `mediumColor`, `lightColor`, `accentColor`, `primaryColor`). The selected palette is stored under `selectedTheme` in `UserDefaults`; `ThemeManager.shared` publishes changes so SwiftUI views update immediately. Color parsing trims whitespace and supports hex values used by habit colors.

## Build and test

```bash
cd ios
brew install xcodegen
xcodegen generate
xcodebuild test \
  -project Tally.xcodeproj \
  -scheme Tally \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -only-testing:TallyTests
```

Remove `-only-testing:TallyTests` to run the XCUITest UI suite too. `WidgetTests.swift` covers snapshot evaluation, day-boundary rollover, weekly reset, Today/weekly section summaries, seven-week activity-grid alignment and future days, legacy snapshot expansion, interactive toggle rules and stale-window shifts, pending-toggle reconciliation into SwiftData, App Group candidate resolution, provisioning-profile parsing, SwiftData projection and snapshot store round trips. See [Testing](testing.md) for what each suite covers and for CI behavior.

## Sideload distribution and LiveContainer

Tally is not in the App Store. It ships a sideload IPA with an AltSource-compatible source JSON; SideStore is recommended, with AltStore and iloader as alternative installers:

- [SideStore installation guide](https://docs.sidestore.io/docs/installation/prerequisites): iloader on a computer once, LocalDevVPN, Developer Mode and trusting the developer app; AltStore and AltServer are not required.
- [AltStore](https://altstore.io/) installs Tally through AltServer and needs AltServer for refreshes. [iloader](https://iloader.app/) is a desktop companion that can load `Tally.ipa` directly and applies AltStore-style App Groups to extensions.
- Source URL: `https://raw.githubusercontent.com/giraycoskun/Tally/main/ios/altstore.json` (the filename is kept for AltSource compatibility).
- Release workflow: `.github/workflows/ios-release.yml`, triggered by `ios-vX.Y.Z` tags or manual dispatch with an existing tag.
- Free Apple IDs are limited to three active apps and app extensions combined (including the sideloader) and 10 App IDs per week. Provisioning profiles expire after seven days; the sideloader must refresh the app. For SideStore, keep Wi-Fi and LocalDevVPN available for installs and refreshes and leave Background App Refresh enabled.
- Direct SideStore, AltStore or iloader installation is required for the **Tally Today** widget. Keep **Tally Widgets** enabled when signing. With SideStore, **Use Main Profile** avoids an extra App ID on a free account, while **Register App ID for Each Extension** gives the widget its own App ID. Removing the extension or denying the App Group leaves the app usable without the widget.

### Optional LiveContainer path

[LiveContainer](https://livecontainer.github.io/docs/installation) runs Tally as a guest app inside one signed app. Standalone LiveContainer requires SideStore 0.6.2+; LiveContainer + SideStore bundles both in one free slot. Import `Tally.ipa` and enable LiveContainer's **Fix Local Notification** app setting if local reminders fail. LiveContainer's docs state that guest apps cannot use app extensions or widgets and that guest app entitlements are not applied to the host app, so the **Tally Today** widget and its App Group snapshot are unavailable. This path is app-only and has not been verified on a physical device with Tally.

### Release workflow

The release workflow validates that the tag matches `ios-v<major>.<minor>.<patch>`, points to a commit on `main`, matches `MARKETING_VERSION` in `ios/Version.xcconfig` and has a non-empty `## [X.Y.Z]` section in `ios/CHANGELOG.md`. It then regenerates the Xcode project, runs `TallyTests` on an available iPhone simulator, archives an unsigned Release build, and runs `ios/scripts/prepare-sideload-app.sh` to ad-hoc sign `TallyWidgets.appex` then `Tally.app` with only the App Group entitlement. It packages `Payload/Tally.app` into `Tally.ipa`, verifies bundle IDs/version, the widget executable, absence of `embedded.mobileprovision`, ad-hoc signatures and the App Group entitlement on both bundles, records size and SHA-256, and uploads the IPA. It stages a draft GitHub release with notes and build details, uploads `Tally.ipa`, updates `ios/altstore.json` on `main` with a `[skip ci]` bot commit, uploads the updated source JSON to the release and publishes the release last. Published releases are immutable; if a release is incomplete, bump the version and publish a new tag. SideStore, AltStore and iloader re-sign both bundles under the user's team and record the team-scoped group in the provisioning profile or `ALTAppGroups`; `TallyAppGroup` resolves the renamed group at runtime. See [Deployment and releases](deployment.md) for the full release checklist.

## Parity and limitations

| Capability | Web PWA | Native iOS |
| --- | --- | --- |
| Local persistence | IndexedDB via Dexie | SwiftData on device |
| Daily, weekly, multi-count habits | Yes | Yes |
| Contribution grids and tappable past days | Yes | Yes |
| Statistics and behavior curve | Recharts | Swift Charts |
| Reordering | Accessible move up/down controls | Drag and drop |
| Themes and day boundary | Yes | Yes |
| JSON export/import | Yes | Yes, with share sheet and file picker |
| Reminder delivery | Permission and stored settings; no durable scheduling | Local notifications with single or periodic schedules, foreground banners, Mark Done quick action, tap-to-open routing and in-app history |
| Optional account sync | Yes (create/sign in, Sync Now, auto sync, sessions, mismatch guard) | Yes (create/sign in, Sync Now, foreground sync, Keychain session, mismatch guard) |
| Sync account UI | Yes | Yes |
| Offline behavior | Service worker app shell and IndexedDB; offline edits sync later | Offline SwiftData app; offline edits sync later |
| Landing page | `/` with interactive demo, manifesto, bento features, PWA/SideStore/AltStore/iloader install options and an optional LiveContainer card | Not applicable |
| Home Screen widget | Not applicable | `Tally Today` small/medium/large in Today Section or Square Grid layouts, gradient progress ring, weekly This week section, tap-to-complete buttons, shared App Group snapshot and queued toggle replay |
| Siri/App Intents discovery, Lock Screen widgets, APNs | Not applicable | Not included (the toggle intent is private to the widget; the layout intent is only the widget configuration) |
| Distribution | HTTPS-hosted PWA | Ad-hoc signed sideload IPA via SideStore, AltStore or iloader, re-signed by the user, seven-day refresh; optional app-only LiveContainer guest path without the widget |

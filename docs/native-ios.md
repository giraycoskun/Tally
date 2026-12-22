# Native iOS

The native client lives in `ios/` and is a SwiftUI app for iOS 17+ backed by SwiftData. It shares the habit model, behavioral rules, themes and JSON export format with the web PWA, and stores all data locally on device.

![Tally iOS home screen](assets/ios-home.png)

![Tally iOS statistics](assets/ios-stats.png)

## Source layout

| Path | Responsibility |
| --- | --- |
| `ios/project.yml` | XcodeGen project definition; generates the committed `Tally.xcodeproj` |
| `ios/Version.xcconfig` | Shared marketing version and build number |
| `ios/Tally/App/TallyApp.swift` | App entry point, SwiftData container, scene-phase notification cleanup and reminder refresh |
| `ios/Tally/App/MainTabView.swift` | Tab shell (Habits, Statistics, Settings), theme/tab-bar appearance, day-boundary timer, DEBUG sample data |
| `ios/Tally/Core/Habit.swift` | SwiftData `Habit` model, enums and computed habit logic |
| `ios/Tally/Core/HabitEntry.swift` | SwiftData `HabitEntry` model |
| `ios/Tally/Core/DateService.swift` | Configurable day boundary and effective-day date helpers |
| `ios/Tally/Core/NotificationService.swift` | Local notification planning, scheduling, cancellation and message copy |
| `ios/Tally/Core/ExportService.swift` | JSON export/import, validation, merge and temp file management |
| `ios/Tally/Core/AppVersion.swift` | Reads marketing version and build number from the bundle |
| `ios/Tally/Design/AppTheme.swift` | Five theme palettes and `ThemeManager` |
| `ios/Tally/Design/ContributionGridView.swift` | Responsive contribution grid with tappable days |
| `ios/Tally/Features/Habits/` | `HabitListView`, `AddHabitView`, `EditHabitView`, `HabitDetailView` |
| `ios/Tally/Features/Statistics/StatisticsView.swift` | Overview cards, weekly chart, rankings and overall activity |
| `ios/Tally/Features/Settings/SettingsView.swift` | Theme, day boundary, reminders, export/import, about, feedback and reset |
| `ios/Tally/Resources/` | Asset catalog and Info.plist |
| `ios/TallyTests/`, `ios/TallyUITests/` | Swift Testing unit tests and XCUITest UI tests |
| `ios/altstore.json`, `ios/altstore/` | AltStore/SideStore source JSON, icon and screenshots |
| `ios/scripts/` | Changelog extractor and AltStore source updater used by release CI |

There are no third-party Swift packages. The app target uses bundle id `giraycoskun.dev.Tally`, deployment target iOS 17.0 and Swift 5 language mode. The generated Xcode project is committed so the app opens without XcodeGen; run `xcodegen generate` inside `ios/` after changing `project.yml` or adding files.

## App lifecycle and state

- `TallyApp` creates a SwiftData `ModelContainer` for `Habit` and `HabitEntry`. When launched with `--uitesting`, it uses an in-memory store so UI tests start clean.
- When the scene becomes active, `TallyApp` clears delivered notifications and resets the badge, then calls `NotificationService.shared.scheduleSmartReminders(for:)` on all fetched habits.
- `MainTabView` hosts three tabs (`Habits`, `Statistics`, `Settings`), applies tab bar colors from the active theme, schedules a timer for the next day boundary, and re-renders tabs by changing a refresh id when the scene becomes active, the theme changes or the day boundary changes.
- Debug builds seed deterministic sample habits once on launch (`seededSampleData_v1` in `UserDefaults`) unless `--uitesting` is passed or habits already exist. Release builds skip seeding.

## SwiftData models and habit logic

`Habit` and `HabitEntry` mirror the web model described in [Data model](data-model.md):

- `Habit` stores name, icon, color hex, creation date, frequency, targets, `sortOrder`, reminder configuration and a cascade-delete relationship to entries.
- `Habit` computed properties implement current/longest streak, completion rate, weekly progress, weekly goal state, total completions, day counts, progress and effective-day completion checks.
- `Habit.makeDayIndex()` builds a day lookup and completed-day set in one pass for contribution grids, recent activity and statistics.
- `toggleCompletion(for:context:)` mutates the matching day's entry or creates one. Views call `modelContext.save()` after modifications so SwiftData persists immediately.
- `DateService.shared` reads `daySwitchHour` from `UserDefaults` (default 0) and applies the effective-day rule everywhere: dates at exact midnight are day markers and are not shifted again; dates before the switch hour belong to the previous day. Weeks start on Sunday.

## Reminders

`NotificationService.shared` uses `UserNotifications` and `DateComponents` calendar triggers:

- **Single reminders:** `effectiveReminderTimes` sorted local times, using identifiers `<habitUUID>-single-<index>`.
- **Periodic reminders:** `periodicReminderHours(startHour:endHour:intervalHours:)` produces inclusive hours from start to end stepping by `max(interval, 1)`, using identifiers `<habitUUID>-periodic-<index>`. Non-positive intervals terminate safely.
- **Completed-today behavior:** if a habit is already complete today, `plannedReminders(for:now:)` schedules its next reminders for the following day with non-repeating triggers; otherwise it schedules repeating calendar triggers.
- **Permission and toggles:** `requestPermission()` requests alert, badge and sound authorization. `NotificationService.isRemindersEnabled` mirrors the `notificationsEnabled` `UserDefaults` key (default true). `syncReminderState(for:)` cancels reminders when disabled and schedules when enabled.
- **Cancellation:** `cancelReminder(forHabitId:)` removes the base identifier, single/periodic identifiers 0 through 23, and sweeps pending and delivered requests whose identifier matches the habit UUID prefix. `cancelAllReminders()` removes all pending requests on reset or global disable.
- **Scheduling sweep:** `scheduleSmartReminders(for:)` calls `syncReminderState` for every habit, so re-enabling reminders, returning to the app or importing JSON also cancels reminders that became disabled.
- **Messages:** single reminders use streak/completion-rate messaging; periodic reminders choose a first-of-day, progress-check or completed-today message.

Reminders on the web cannot match durable background scheduling. The shared habit model preserves reminder configuration so JSON exports move plans between clients.

## Export and import

`ExportService.shared` operates on Codable `ExportData`, `ExportableHabit` and `ExportableHabitEntry` structures matching the web JSON format:

- **Dates:** ISO-8601 encoding; the decoder accepts both plain timestamps (`2026-02-07T12:00:00Z`) and web fractional-second timestamps.
- **Sort order compatibility:** `ExportableHabit` records `hasExplicitSortOrder` separately from the decoded `sortOrder` default of `0`. Missing sort order appends imported habits; explicit values (including 0) are applied to new and existing habits.
- **Validation:** rejects invalid root/export dates, more than 1,000 habits, more than 50,000 entries per habit, malformed ids, names/icons, colors, invalid booleans/integers, non-positive weekly targets or periodic intervals, invalid reminder types, more than 64 reminder times, invalid dates and invalid identifier bounds. Periodic reminders with reminders enabled require valid start and end times.
- **Merge:** `applyImport(_:to:context:)` matches existing habits by UUID, updates matching fields and entries, inserts new habits and entries, saves the context and returns the combined habit list (existing plus inserted). `SettingsView` passes that returned list to `scheduleSmartReminders` after import.
- **Files:** exports are written to the temporary directory as `tally-export-YYYY-MM-DD.json` and shared with `UIActivityViewController`. `removeExportFile` and `removeAllExportFiles` only delete files with the `tally-export-` prefix and `.json` extension.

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

### Settings (`SettingsView`)

- Theme color picker with five palettes.
- Day Starts At picker (midnight through 6 AM).
- Enable Reminders toggle with permission request and scheduling/cancellation.
- Export as JSON share sheet and Import from JSON file picker with confirmation, validation errors and post-import reminder rescheduling.
- About: app version (`AppVersion.version`), habit count and total entries.
- Feedback mailto and App Store links.
- Reset All Data alert that deletes habits, saves, cancels reminders and removes temporary export files.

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

Remove `-only-testing:TallyTests` to run the XCUITest UI suite too. See [Testing](testing.md) for what each suite covers and for CI behavior.

## AltStore and SideStore distribution

Tally is not in the App Store. It ships an unsigned IPA with an AltStore source:

- Source URL: `https://raw.githubusercontent.com/giraycoskun/Tally/main/ios/altstore.json`
- Release workflow: `.github/workflows/ios-release.yml`, triggered by `ios-vX.Y.Z` tags or manual dispatch with an existing tag.
- Free Apple IDs can sign up to three sideloaded apps and provisioning profiles expire after seven days; AltStore/SideStore must refresh the app. Background App Refresh should stay enabled.

The release workflow validates that the tag matches `ios-v<major>.<minor>.<patch>`, points to a commit on `main`, matches `MARKETING_VERSION` in `ios/Version.xcconfig` and has a non-empty `## [X.Y.Z]` section in `ios/CHANGELOG.md`. It then regenerates the Xcode project, runs `TallyTests` on an available iPhone simulator, archives an unsigned Release build, packages `Payload/Tally.app` into `Tally.ipa`, checks that no `_CodeSignature` is present and verifies bundle id and version from `Info.plist`. It stages a draft GitHub release with notes and build details, uploads `Tally.ipa`, updates `ios/altstore.json` on `main` with a `[skip ci]` bot commit, uploads the updated source JSON to the release and publishes the release last. Published releases are immutable; if a release is incomplete, bump the version and publish a new tag. See [Deployment and releases](deployment.md) for the full release checklist.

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
| Reminder delivery | Permission and stored settings; no durable scheduling | Local notifications with single or periodic schedules |
| Sync account UI | Yes (auth only) | No; local-only app |
| Offline behavior | Service worker app shell and IndexedDB | Fully offline SwiftData app |
| Landing page | `/` with product overview, install cards, capability groups and screenshot gallery | Not applicable |
| Widgets, Siri/App Intents, APNs | Not applicable | Not included in free-signed build |
| Distribution | HTTPS-hosted PWA | Unsigned IPA via AltStore/SideStore, seven-day refresh |

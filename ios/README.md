# Tally for iOS

The native SwiftUI client for Tally, a local-first habit tracker. Habits,
entries and settings live on device with SwiftData. The app is released as a
sideload IPA for SideStore, with AltStore and iloader as alternative
installers: the IPA carries an ad-hoc signature only so the sideloader can
discover the shared App Group, then the sideloader re-signs it with the user's
own Apple ID. The source JSON keeps the AltSource-compatible `ios/altstore.json`
filename so existing clients remain compatible.

![Home](altstore/screenshots/home.png)

## What is here

```text
ios/
  Shared/                   Theme palette, hex color parser, App Group resolver and widget snapshot model
  Tally/                    SwiftUI app target
    App/                    App entry point, tab navigation and router
    Core/                   Models, date service, reminders, notification inbox, export, sync client/state/keychain, app version, widget snapshot publisher
    Design/                 AppTheme wrapper and contribution grid
    Features/               Habits, statistics, notifications and settings screens
    Resources/              Assets.xcassets and Info.plist
  TallyWidgets/             WidgetKit extension: Tally Today (small, medium and large; Today Section and Square Grid layouts)
  TallyTests/               Swift Testing unit tests
  TallyUITests/             XCUITest UI tests
  altstore.json             AltSource-compatible source consumed by SideStore
  altstore/                 Source icon and screenshots
  project.yml               XcodeGen project definition
  Version.xcconfig          Marketing version and build number
  CHANGELOG.md              Release notes extracted by the release workflow
  scripts/                  Changelog, AltSource updater and sideload signing helpers
```

The generated `Tally.xcodeproj` is committed so the app opens without XcodeGen.
Use Xcode 16 or newer and an iOS 17+ SDK/simulator. Regenerate it after changing
`project.yml` or adding files:

```bash
brew install xcodegen
cd ios
xcodegen generate
open Tally.xcodeproj
```

## Architecture

- **SwiftUI, iOS 17+**, universal iPhone/iPad app, no third-party packages.
- **SwiftData** models `Habit` and `HabitEntry`. A habit stores its name, icon,
  color, frequency (`.daily` or `.weekly` with `targetPerWeek`), `dailyTarget`,
  `sortOrder`, reminder configuration (single time or periodic interval range)
  and cascade-deleted entries. Computed properties provide current/longest
  streaks, completion rate, weekly progress and total completions.
- **Contribution grid** is a reusable SwiftUI view in `Design/` that fills the
  available width with tappable days and uses the habit color for completed
  cells.
- **Tally Today widget.** `TallyWidgets` is a WidgetKit extension offering one
  Home Screen widget in small, medium and large sizes with a configurable
  **Layout** option: **Today Section** (default) or **Square Grid**. The Today
  Section layout has a partial gradient completion ring and a 7-day strip;
  when weekly habits exist, small, medium and large widgets add a matching
  **This week** section with a weekly progress ring, weekly-only habit rows
  and a weekly activity strip (small uses two compact stacked cards). The
  Square Grid layout shows a seven-week activity heatmap. Small shows the
  Today summary and next-habit action pill; medium adds habit rows; large
  shows full sections or the grid plus habit rows. The
  app projects SwiftData into a compact snapshot in the shared App Group
  (`WidgetSnapshotPublisher`), and the widget evaluates it against the current
  time using the same daily, weekly and day-boundary rules as the app.
  Snapshots are republished on every habit mutation, import, reset, theme or
  day-boundary change, foreground activation and in-app day rollover; WidgetKit
  timelines also refresh at the next day boundary. Widget taps run an
  `AppIntent` in the extension that updates the snapshot immediately and queues
  a pending toggle; Tally replays queued toggles into SwiftData on launch or
  foreground activation and republishes the snapshot. Tapping elsewhere on the
  widget opens Tally.
- **App Group resolution.** The canonical group is
  `group.giraycoskun.dev.Tally`, declared in both entitlements and
  `TallyAppGroupIdentifier` in both Info.plists. SideStore re-signs under the
  user's team and registers the group in the embedded provisioning profile
  (AltStore-compatible signing writes the renamed group into `ALTAppGroups`);
  `TallyAppGroup` resolves the granted group at runtime from the canonical ID,
  `ALTAppGroups` (own bundle and containing app) or `embedded.mobileprovision`
  App Groups, trying `containerURL(forSecurityApplicationGroupIdentifier:)` for
  each candidate. If no group is granted, the app skips snapshot writes and the
  widget shows its empty state. LiveContainer guest apps do not apply guest
  entitlements and cannot register app extensions, so the widget requires a
  direct SideStore, AltStore or iloader install.
- **Day boundary.** `DateService.shared` applies the configurable day switch
  hour (0–6 AM, stored in `UserDefaults`) to every date calculation. Midnight
  dates are treated as day markers and are not transformed a second time. The
  widget uses the same logic with an explicit `daySwitchHour` from the snapshot,
  since an extension does not share the app's standard `UserDefaults`.
- **Reminders and inbox.** `NotificationService.shared` schedules daily single
  notifications or periodic notifications across a time range with
  `UserNotifications`, presents banners while Tally is open, and records real
  deliveries in `NotificationInbox`. Habit reminders carry a **Mark Done**
  action: from a notification's long-press menu it advances that habit once
  using the app's completion rules, runs in the background, saves to SwiftData,
  reschedules reminders and updates the widget snapshot. A multi-count habit
  increments by one, and an already-completed habit is left unchanged. The
  Notifications tab shows history with unread state and opens the matching habit
  when a reminder is tapped. Delivered notifications stay in iOS Notification
  Center; only the app icon badge resets when Tally becomes active.
- **Export/import.** `ExportService.shared` encodes and decodes JSON compatible
  with the web app's export structure, including preferences and the
  notification inbox history, and reconciles pending widget toggles before
  exporting. Import merges habits, history and preferences, stamps imported
  records for sync, clears matching local tombstones and republishes the widget
  snapshot; notification permission and widget placement remain device-managed.
- **Optional account sync.** Settings → Sync can create an account or sign in to
  an existing one against a self-hosted Tally server (server URL, username and
  one-time sync code). `SyncService` sends habit/entry records and deletion
  tombstones to `POST /api/sync`, applies merged changes with revision cursors
  and last-writer-wins conflict handling, and keeps local data untouched when
  offline or when a session expires. `SyncStateStore` stores the cursor,
  reconciled record timestamps and tombstones in
  `Library/Application Support/Tally/sync-state.json`; the account and session
  token are stored in the iOS Keychain with a `UserDefaults` install marker so
  a fresh reinstall requires signing in again. A local sync state belonging to
  another account pauses sync and requires explicit **Replace Local Data with
  Account Data** confirmation. Habit reminder configuration travels with
  habits, but theme, day boundary, reminders toggle, notification permission,
  notification inbox and widget placement stay device-local. Reinstalling and
  signing in with the same username and sync code restores synced habits and
  completion history from the server. Server testing over
  `http://127.0.0.1:3000` is allowed by `NSAllowsLocalNetworking`; use HTTPS in
  production.
- **Theme.** `ThemeColor` (in `Shared/`) and `AppTheme` provide the five matte
  palettes, stored under the `selectedTheme` app storage key. The widget reads
  the selected theme from the snapshot.

## Run on a simulator or device

Open `ios/Tally.xcodeproj` and run the **Tally** scheme, or build from the
command line:

```bash
xcodebuild build \
  -project ios/Tally.xcodeproj \
  -scheme Tally \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

Local reminders can be scheduled, delivered and opened in the iOS Simulator.
Notification sound, haptics, lock-screen presentation and Focus interactions
still need a physical-device check; the app has no APNs push capability.

## Add the Home Screen widget

1. Install the app with SideStore or Xcode and open Tally once. Keep **Tally
   Widgets** enabled when SideStore asks about app extensions; the LiveContainer
   guest path cannot use the widget. Debug builds seed sample habits; Release
   builds start empty until you add habits.
2. Long-press an empty area of the Home Screen, tap **Edit** (the paintbrush),
   then **Add Widget**.
3. Search for **Tally**, choose **Tally Today**, pick the small, medium or large
   preview and tap **Add Widget**. Tap **Done**.
4. Complete a habit in Tally and return to the Home Screen; the widget updates
   from the new snapshot. You can also tap the action pill on the small widget
   or a checkmark in the medium/large widget to update it without opening Tally.
5. To change layouts, touch and hold the widget, choose **Edit Widget**, then
   pick **Today Section** or **Square Grid** under **Layout**.

The Today Section layout shows the same **Today** completion count as Tally's
Today panel. Its progress ring fills partially with a gradient for
`completed/total`; the 7-day strip mirrors the Last 7 Days blend, with today
outlined. When weekly habits exist, small, medium and large widgets add a **This
week** section styled like Today: it contains only weekly habits, with an
aggregate weekly completion ring (`weekly completions/weekly targets`), a
weekly-only 7-day strip (medium/large) or up to two compact weekly rows
(small), goal counts and rows that show weekly progress. Daily habit rows stay
in Today; weekly rows appear only in This week. The Square Grid layout renders
seven weeks of daily completion intensity in a square heatmap, with today
outlined, and keeps the habit check buttons beside it (or the action pill on
small).

The small widget's action pill completes the first unfinished habit (multi-count
habits advance one step at a time) and switches to **All done today** when
everything is complete. Medium and large checkmarks toggle completion for today,
including undoing a completion, in both layouts. Widget taps update the widget
immediately and are saved to SwiftData the next time Tally opens or returns to
the foreground. When sideloading with SideStore, keep the **Tally Widgets**
extension enabled so the App Group is provisioned for both bundles.

## Tests

```bash
cd ios
xcodegen generate
xcodebuild test \
  -project Tally.xcodeproj \
  -scheme Tally \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -only-testing:TallyTests
```

Drop `-only-testing:TallyTests` to also run `TallyUITests`. The unit tests cover
color/theme helpers, the day boundary and habit date calculations, habit enums,
export/import encoding, reminder planning and the **Mark Done** notification
category and completion rules, plus widget snapshot evaluation, day-boundary
rollover, weekly reset, interactive toggle rules, stale-window shifts, legacy
snapshot decoding, pending-toggle reconciliation into SwiftData, App Group
resolution, provisioning-profile parsing, publisher projection and snapshot
store round trips, using Swift Testing and an in-memory SwiftData container
where needed.

## Install with SideStore, AltStore or iloader

No paid Apple Developer account is required. SideStore is recommended for the
full app and the **Tally Today** widget; AltStore and iloader can also load
`Tally.ipa`.

### SideStore

1. Install [SideStore](https://docs.sidestore.io/docs/installation/prerequisites)
   with its official guide: connect to a computer once with
   [iloader](https://iloader.app/), trust the developer app, enable Developer
   Mode and connect LocalDevVPN.
2. Add the source
   `https://raw.githubusercontent.com/giraycoskun/Tally/main/ios/altstore.json`
   in SideStore (SideStore accepts AltSource JSON; the filename is kept for
   compatibility), or download `Tally.ipa` from the latest `ios-v*` GitHub
   release and choose it in **My Apps**.
3. Sign in with your Apple Account. When SideStore asks about app extensions,
   keep **Tally Widgets** enabled: choose **Keep App Extensions (Use Main
   Profile)** to avoid registering an extra App ID on a free account, or **Keep
   App Extensions (Register App ID for Each Extension)** to give the widget its
   own App ID. **Remove App Extensions** disables the widget.
4. Keep Wi-Fi and LocalDevVPN connected when installing, updating or
   refreshing, and keep Background App Refresh enabled so SideStore can renew
   the seven-day free-account signature.

The app and widget share one App Group. SideStore registers the group under your
team (usually `group.giraycoskun.dev.Tally.<TEAMID>`) and records it in the
embedded provisioning profile; `TallyAppGroup` reads the profile and
`ALTAppGroups` so the widget resolves the renamed group at runtime. Removing the
widget extension or denying the App Group leaves the app usable but disables
the widget.

Free Apple IDs are limited to three active apps and app extensions combined
(including the sideloader) and 10 App IDs per week. A build expires after seven
days unless SideStore refreshes it. Refresh before expiry to keep the app and
its data.

Sideloader re-signing (SideStore, AltStore and iloader) and the widget's App
Group are covered by the resolver unit tests but have not been verified on a
physical device in this repository. If **Tally Today** stays empty after a
SideStore install, confirm the extension was kept and refresh Tally in
SideStore before removing the widget.

### AltStore and iloader

- [AltStore](https://altstore.io/) installs Tally through AltServer and needs
  AltServer available for refreshes. Add the AltSource-compatible source or
  choose `Tally.ipa` in **My Apps**, and keep **Tally Widgets** enabled when
  signing.
- [iloader](https://iloader.app/) is a desktop companion that can load
  `Tally.ipa` directly. Keep **Tally Widgets** enabled; iloader applies
  AltStore-style App Groups to app extensions.

### Optional: LiveContainer

[LiveContainer](https://livecontainer.github.io/docs/installation) can run Tally
as a guest app inside one signed app, avoiding a separate app slot for Tally.
Install LiveContainer from its official guide (standalone requires SideStore
0.6.2+, or use LiveContainer + SideStore to bundle both in one slot), import
`Tally.ipa`, and enable LiveContainer's **Fix Local Notification** app setting
if reminders do not work.

LiveContainer's documentation says guest apps cannot use app extensions or
widgets and guest app entitlements are not applied to the host app. Tally's
**Tally Today** widget and its shared App Group snapshot therefore require a
direct SideStore, AltStore or iloader installation. The LiveContainer path is
app-only and has not been verified on a physical device with Tally.

## Release a new version

Both clients share the same semantic version number. The iOS app uses tags named
`ios-vX.Y.Z`, so web/server tags (`vX.Y.Z`) never trigger an iOS release.
Existing releases made before the monorepo merge live under their original
`vX.Y.Z` tags and stay in the AltSource version history.

1. Update `Version.xcconfig`:

   ```text
   MARKETING_VERSION = 1.4.2
   CURRENT_PROJECT_VERSION = 10
   ```

2. Add a matching `## [1.4.2] - YYYY-MM-DD` section to `CHANGELOG.md`.
3. Commit and merge to `main`.
4. Tag the `main` commit and push:

   ```bash
   git tag ios-v1.4.2
   git push origin ios-v1.4.2
   ```

`.github/workflows/ios-release.yml` then validates the tag is on `main`, checks
the version and changelog, regenerates the project, runs the unit tests,
archives an unsigned Release build, and runs
`ios/scripts/prepare-sideload-app.sh` to ad-hoc sign `TallyWidgets.appex` and
`Tally.app` with the App Group entitlement. It packages `Tally.ipa`, verifies
the bundle IDs/version, the widget extension, absence of a provisioning
profile, ad-hoc signatures and the App Group on both bundles, updates
`altstore.json` on `main` with a `[skip ci]` commit, attaches `Tally.ipa` and
`altstore.json` to a draft GitHub release, and publishes it last so
immutable-release protection locks a complete release.

AltSource updates need a token with write access to `main`. If branch
protection blocks `GITHUB_TOKEN`, allow the Actions bot to push that one file
or move the source update to a small dedicated workflow. To resume an
interrupted draft release without moving its tag, run the `iOS release`
workflow manually from `main` with the `ios-vX.Y.Z` tag as input. A published
release is immutable; if it is incomplete, bump the version and publish a new
tag.

## Limitations

- **Sync is optional and account-scoped.** Without connecting in Settings, data
  stays only in SwiftData on the device and JSON export/import remains
  available. Synced data is not end-to-end encrypted; conflicts resolve by
  client `updatedAt` with a device-id tie-break. Theme, day boundary, reminder
  preferences/permissions, notification history and widget placement do not
  sync between devices.
- **Reminders need permission.** Notifications require user authorization, and
  scheduling is managed by iOS (Focus modes and notification settings can affect
  delivery). Local notifications do not wake the app when delivered, so history
  is synced from iOS delivered notifications when Tally opens; reminders cleared
  from Notification Center before then cannot be recovered. Choosing **Mark
  Done** can launch Tally in the background to save the completion. The inbox is
  stored locally on the device.
- **Widget is Home Screen only.** `Tally Today` supports small, medium and large
  Home Screen widgets with a **Layout** option (**Today Section** or **Square
  Grid**) and tap-to-complete controls. It has no Lock Screen accessories,
  Siri-discoverable App Intents or APNs. The small widget completes the next
  unfinished habit; medium and large checkmarks toggle completion for today,
  including undo, in every layout, and the small widget's weekly rows also
  toggle completion. The **This week** section appears in Today Section on
  small, medium and large widgets when weekly habits exist. Tapping elsewhere
  on the widget opens Tally.
- **Sideloading must keep the App Group and widget extension.** When SideStore
  asks about extensions, keep **Tally Widgets** enabled (**Use Main Profile**
  avoids an extra App ID on a free account; **Register App ID for Each
  Extension** gives the widget its own App ID). Keep **Tally Widgets** enabled
  when signing with AltStore or iloader too. If a sideloader strips the
  extension or the App Group entitlement, the widget shows its empty state.
  Direct SideStore, AltStore or iloader installation is required for the
  widget; LiveContainer guest apps cannot use extensions or guest App Group
  entitlements.
- **Physical-device verification.** The App Group resolver is covered by unit
  tests, but SideStore, AltStore and iloader re-signing and LiveContainer
  behavior have not been verified on a physical device in this repository. If
  **Tally Today** stays empty after a sideload, confirm the extension was kept
  and refresh the app with the sideloader.
- **Free provisioning expires.** The sideloader must refresh the signature every
  seven days.

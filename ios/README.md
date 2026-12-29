# Tally for iOS

The native SwiftUI client for Tally, a local-first habit tracker. Habits,
entries and settings live on device with SwiftData. The app is released as a
sideload IPA for AltStore and SideStore: the IPA carries an ad-hoc signature
only so the sideloader can discover the shared App Group, then AltStore or
SideStore re-signs it with the user's own Apple ID.

![Home](altstore/screenshots/home.png)

## What is here

```text
ios/
  Shared/                   Theme palette, hex color parser, App Group resolver and widget snapshot model
  Tally/                    SwiftUI app target
    App/                    App entry point, tab navigation and router
    Core/                   Models, date service, reminders, notification inbox, export, app version, widget snapshot publisher
    Design/                 AppTheme wrapper and contribution grid
    Features/               Habits, statistics, notifications and settings screens
    Resources/              Assets.xcassets and Info.plist
  TallyWidgets/             WidgetKit extension: Tally Today (small and medium)
  TallyTests/               Swift Testing unit tests
  TallyUITests/             XCUITest UI tests
  altstore.json             AltStore/SideStore source
  altstore/                 Source icon and screenshots
  project.yml               XcodeGen project definition
  Version.xcconfig          Marketing version and build number
  CHANGELOG.md              Release notes extracted by the release workflow
  scripts/                  Changelog, AltStore and sideload signing helpers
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
  Home Screen widget in small and medium sizes. Small shows today's completion
  ring, a 7-day strip and a button to complete the next unfinished habit; medium
  adds the three leading habit rows plus a `+N more habits` row, each with a
  checkmark that toggles completion for today. The app projects SwiftData into a
  compact snapshot in the shared App Group (`WidgetSnapshotPublisher`), and the
  widget evaluates it against the current time using the same daily, weekly and
  day-boundary rules as the app. Snapshots are republished on every habit
  mutation, import, reset, theme or day-boundary change, foreground activation
  and in-app day rollover; WidgetKit timelines also refresh at the next day
  boundary. Widget taps run an `AppIntent` in the extension that updates the
  snapshot immediately and queues a pending toggle; Tally replays queued toggles
  into SwiftData on launch or foreground activation and republishes the
  snapshot. Tapping elsewhere on the widget opens Tally.
- **App Group resolution.** The canonical group is
  `group.giraycoskun.dev.Tally`, declared in both entitlements and
  `TallyAppGroupIdentifier` in both Info.plists. AltStore/SideStore re-sign
  under the user's team and rename the group; `TallyAppGroup` resolves the
  granted group at runtime from the canonical ID, `ALTAppGroups` (own bundle
  and containing app) or `embedded.mobileprovision` App Groups, trying
  `containerURL(forSecurityApplicationGroupIdentifier:)` for each candidate. If
  no group is granted, the app skips snapshot writes and the widget shows its
  empty state.
- **Day boundary.** `DateService.shared` applies the configurable day switch
  hour (0–6 AM, stored in `UserDefaults`) to every date calculation. Midnight
  dates are treated as day markers and are not transformed a second time. The
  widget uses the same logic with an explicit `daySwitchHour` from the snapshot,
  since an extension does not share the app's standard `UserDefaults`.
- **Reminders and inbox.** `NotificationService.shared` schedules daily single
  notifications or periodic notifications across a time range with
  `UserNotifications`, presents banners while Tally is open, and records real
  deliveries in `NotificationInbox`. The Notifications tab shows that history
  with unread state and opens the matching habit when a reminder is tapped.
  Delivered notifications stay in iOS Notification Center; only the app icon
  badge resets when Tally becomes active.
- **Export/import.** `ExportService.shared` encodes and decodes JSON compatible
  with the web app's export structure, including preferences and the
  notification inbox history, and reconciles pending widget toggles before
  exporting. Import merges habits, history and preferences and republishes the
  widget snapshot; notification permission and widget placement remain
  device-managed.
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

1. Install the app with AltStore, SideStore or Xcode and open Tally once. Debug
   builds seed sample habits; Release builds start empty until you add habits.
2. Long-press an empty area of the Home Screen, tap **Edit** (the paintbrush),
   then **Add Widget**.
3. Search for **Tally**, choose **Tally Today**, pick the small or medium preview
   and tap **Add Widget**. Tap **Done**.
4. Complete a habit in Tally and return to the Home Screen; the widget updates
   from the new snapshot. You can also tap the action pill on the small widget
   or a checkmark in the medium widget to update it without opening Tally.

The widget shows the same **Today** completion count as Tally's Today panel.
Ring segments follow each habit's color and daily progress (multi-count habits
fill partially; weekly habits fill when done today). The 7-day strip mirrors the
Last 7 Days blend, with today outlined. Medium rows show daily progress or
weekly goal progress; the trailing check reflects completion today.

The small widget's action pill completes the first unfinished habit (multi-count
habits advance one step at a time) and switches to **All done today** when
everything is complete. Medium checkmarks toggle completion for today, including
undoing a completion. Widget taps update the widget immediately and are saved to
SwiftData the next time Tally opens or returns to the foreground. Keep the
**Tally Widgets** extension enabled when sideloading so the App Group is
provisioned for both bundles.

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
color/theme helpers, the day boundary and habit date calculations, habit enums
and export/import encoding, plus widget snapshot evaluation, day-boundary
rollover, weekly reset, interactive toggle rules, stale-window shifts, legacy
snapshot decoding, pending-toggle reconciliation into SwiftData, App Group
resolution, provisioning-profile parsing, publisher projection and snapshot
store round trips, using Swift Testing and an in-memory SwiftData container
where needed.

## Install with AltStore or SideStore

No paid Apple Developer account is required.

1. Install [AltStore](https://altstore.io/) (with AltServer on a Mac/PC) or
   [SideStore](https://sidestore.io/).
2. Add the source
   `https://raw.githubusercontent.com/giraycoskun/Tally/main/ios/altstore.json`
   or download `Tally.ipa` from the latest GitHub release.
3. In AltStore, open **My Apps**, tap **+**, choose the IPA and sign in with your
   Apple ID. Keep the **Tally Widgets** extension enabled when signing.
4. Keep Background App Refresh enabled so AltStore can renew the seven-day
   free-account signature.

The app and widget share one App Group. AltStore writes the re-signed group name
into `ALTAppGroups`; SideStore registers it under your team and records it in
the embedded provisioning profile. Tally checks both at runtime, so the widget
keeps working when the group is renamed. Removing the widget extension or
denying the App Group leaves the app usable but disables the widget.

Free Apple IDs can sign at most three sideloaded apps. A build expires after
seven days unless AltStore refreshes it. Refresh before it expires to keep the
app and its data.

## Release a new version

Both clients share the same semantic version number. The iOS app uses tags named
`ios-vX.Y.Z`, so web/server tags (`vX.Y.Z`) never trigger an iOS release.
Existing releases made before the monorepo merge live under their original
`vX.Y.Z` tags and stay in the AltStore version history.

1. Update `Version.xcconfig`:

   ```text
   MARKETING_VERSION = 1.4.1
   CURRENT_PROJECT_VERSION = 9
   ```

2. Add a matching `## [1.4.1] - YYYY-MM-DD` section to `CHANGELOG.md`.
3. Commit and merge to `main`.
4. Tag the `main` commit and push:

   ```bash
   git tag ios-v1.4.1
   git push origin ios-v1.4.1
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

AltStore source updates need a token with write access to `main`. If branch
protection blocks `GITHUB_TOKEN`, allow the Actions bot to push that one file
or move the source update to a small dedicated workflow. To resume an
interrupted draft release without moving its tag, run the `iOS release`
workflow manually from `main` with the `ios-vX.Y.Z` tag as input. A published
release is immutable; if it is incomplete, bump the version and publish a new
tag.

## Limitations

- **Local-only data.** The iOS app does not sync with the Tally server yet; data
  stays in SwiftData on the device. Use JSON export/import to move data.
- **Reminders need permission.** Notifications require user authorization, and
  scheduling is managed by iOS (Focus modes and notification settings can affect
  delivery). Local notifications do not wake the app in the background, so
  history is synced from iOS delivered notifications when Tally opens; reminders
  cleared from Notification Center before then cannot be recovered. The inbox
  is stored locally on the device.
- **Widget is Home Screen only.** `Tally Today` supports small and medium Home
  Screen widgets with tap-to-complete controls. It has no Lock Screen
  accessories, configuration options, Siri-discoverable App Intents or APNs. The
  small widget completes the next unfinished habit; medium checkmarks toggle
  completion for today, including undo. Tapping elsewhere on the widget opens
  Tally.
- **Sideloading must keep the App Group and widget extension.** If a sideloader
  strips the extension or the App Group entitlement, the widget shows its empty
  state. The app and widget also count as separate App IDs under the user's team.
- **Free provisioning expires.** AltStore/SideStore must refresh the signature
  every seven days.

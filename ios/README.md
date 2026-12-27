# Tally for iOS

The native SwiftUI client for Tally, a local-first habit tracker. Habits,
entries and settings live on device with SwiftData; the app is released as an
**unsigned IPA** for AltStore and SideStore, signed with the user's own Apple
ID.

![Home](altstore/screenshots/home.png)

## What is here

```text
ios/
  Tally/                    SwiftUI app target
    App/                    App entry point, tab navigation and router
    Core/                   Models, date service, reminders, notification inbox, export, app version
    Design/                 Theme palette and contribution grid
    Features/               Habits, statistics, notifications and settings screens
    Resources/              Assets.xcassets and Info.plist
  TallyTests/               Swift Testing unit tests
  TallyUITests/             XCUITest UI tests
  altstore.json             AltStore/SideStore source
  altstore/                 Source icon and screenshots
  project.yml               XcodeGen project definition
  Version.xcconfig          Marketing version and build number
  CHANGELOG.md              Release notes extracted by the release workflow
  scripts/                  Changelog and AltStore release helpers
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
- **Day boundary.** `DateService.shared` applies the configurable day switch
  hour (0–6 AM, stored in `UserDefaults`) to every date calculation. Midnight
  dates are treated as day markers and are not transformed a second time.
- **Reminders and inbox.** `NotificationService.shared` schedules daily single
  notifications or periodic notifications across a time range with
  `UserNotifications`, presents banners while Tally is open, and records real
  deliveries in `NotificationInbox`. The Notifications tab shows that history
  with unread state and opens the matching habit when a reminder is tapped.
  Delivered notifications stay in iOS Notification Center; only the app icon
  badge resets when Tally becomes active.
- **Export/import.** `ExportService.shared` encodes and decodes JSON compatible
  with the web app's export structure.
- **Theme.** `AppTheme` / `ThemeColor` provide the five matte palettes, stored
  under the `selectedTheme` app storage key.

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
and export/import encoding, using Swift Testing and an in-memory SwiftData
container where needed.

## Install with AltStore or SideStore

No paid Apple Developer account is required.

1. Install [AltStore](https://altstore.io/) (with AltServer on a Mac/PC) or
   [SideStore](https://sidestore.io/).
2. Add the source
   `https://raw.githubusercontent.com/giraycoskun/Tally/main/ios/altstore.json`
   or download `Tally.ipa` from the latest GitHub release.
3. In AltStore, open **My Apps**, tap **+**, choose the IPA and sign in with your
   Apple ID.
4. Keep Background App Refresh enabled so AltStore can renew the seven-day
   free-account signature.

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
   MARKETING_VERSION = 1.4.0
   CURRENT_PROJECT_VERSION = 8
   ```

2. Add a matching `## [1.4.0] - YYYY-MM-DD` section to `CHANGELOG.md`.
3. Commit and merge to `main`.
4. Tag the `main` commit and push:

   ```bash
   git tag ios-v1.4.0
   git push origin ios-v1.4.0
   ```

`.github/workflows/ios-release.yml` then validates the tag is on `main`, checks
the version and changelog, regenerates the project, runs the unit tests, builds
an unsigned archive, packages `Tally.ipa`, verifies the bundle ID/version and
the absence of `_CodeSignature`, updates `altstore.json` on `main` with a
`[skip ci]` commit, attaches `Tally.ipa` and `altstore.json` to a draft GitHub
release, and publishes it last so immutable-release protection locks a complete
release.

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
- **No widgets, Siri or App Intents in this release.** Widgets need an App Group
  and an extension; free provisioning does not provide a durable App Group.
- **Free provisioning expires.** AltStore/SideStore must refresh the signature
  every seven days.

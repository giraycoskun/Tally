# Changelog

All notable changes to the native Tally iOS app are recorded here. The iOS app
shares its semantic version number with the web/PWA app and publishes releases
from tags named `ios-v<major>.<minor>.<patch>`.

## [1.4.2] - 2026-12-31
### Added
- Tally Today widget Layout option (Today Section or Square Grid) in small, medium and large sizes, a partial gradient progress ring, a This week section containing only weekly habits with weekly progress, and a seven-week Square Grid activity heatmap. Existing tap-to-complete actions work in every layout.
- Optional account sync in Settings: create or connect an account, replicate habits and entries with conflict resolution and tombstones, store sessions in Keychain, and restore synced data after reinstall.
- Mark Done action on habit reminders completes one step using the existing day-boundary rules, advances multi-count habits once, never undoes completion and republishes the widget snapshot.
- JSON export/import restores settings and notification history, includes pending widget toggles and requests notification permission after import when restored reminders need it.
### Changed
- Widget snapshots store seven weeks of daily counts with legacy seven-day snapshot expansion.
- Sideload installation guidance now leads with SideStore and documents AltStore, iloader and the optional app-only LiveContainer path.

## [1.4.1] - 2026-12-27
### Added
- Tally Today Home Screen widget in small and medium sizes with tap-to-complete controls: the small action pill completes the next unfinished habit (advancing multi-count habits one step at a time and showing "All done today" when complete), and medium checkmarks toggle completion for today including undo. Widget taps update the shared App Group snapshot immediately and queue pending toggles that Tally replays into SwiftData on launch or foreground.
- Notifications tab with an unread badge and local notification history, permission guidance, unread rows, a Settings notification history link and tap-to-open habit routing. Foreground reminders present banners and are recorded in the inbox.
### Changed
- Delivered notifications stay in Notification Center when Tally opens; only the app icon badge resets on activation. Delivered notifications are synced into the inbox on launch and foreground activation.
- Sideload IPA builds ad-hoc sign Tally and the Tally Widgets extension with the shared App Group and verify the widget extension, App Intents metadata, ad-hoc signatures and the App Group entitlement.
### Fixed
- Reminder rescheduling no longer races with asynchronous cancellation and deletes newly scheduled notifications.

## [1.4.0] - 2026-12-22
### Added
- Shared semantic version with the web/PWA app (1.4.0).
### Changed
- Habit list normalizes legacy or duplicate sort order when habits change.
### Fixed
- Reminders are rescheduled after JSON import; reminders disabled in imported data are cancelled.
- Settings About row no longer repeats the word "Version".

## [1.3.1] - 2026-03-01
- Add JSON export and import for Habits.
- Update UI  on Today and Hbait views.

## [1.3.0] - 2026-02-07
- Added sort order for Habit views.
- Add migratino plan for habit data.
    
## [1.2.0] - 2026-02-06
### Added
- Multiple per Day option for Habits.
- Unit and UI Tests are added to the project.

## [1.1.0] - 2026-02-06
### Added
- Alstore Source Files are added to the project.
- Dynamic Theming is added to the project.
- Day Boundary setting is added to the project.
- Dynamic App Version is added to the UI.
- Creation Date is shown at Habit Detail View.
- Add additional stat overviews and behaviour curve.
### Fixed
- IPA name is fixed at CI/CD in Github Actions.
- Trigger UI refresh at day change if it is open.

## [1.0.0] - 2026-02-04
### Added
- Initial release

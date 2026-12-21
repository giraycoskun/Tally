# Changelog

All notable changes to the native Tally iOS app are recorded here. The iOS app
shares its semantic version number with the web/PWA app and publishes releases
from tags named `ios-v<major>.<minor>.<patch>`.

## [Unreleased]

## [1.4.0] - 2026-12-21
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

# Changelog

All notable changes to the Tally web app/PWA, sync server and native iOS app are
recorded here. Both clients share a single semantic version number; the native
iOS app keeps additional platform notes in [`ios/CHANGELOG.md`](ios/CHANGELOG.md).

The project follows semantic versioning. Web/server releases use tags named
`vX.Y.Z`; native iOS releases use `ios-vX.Y.Z` from the same shared version.

## [1.4.2] - 2026-12-31

### Added

- Optional account sync across the web/PWA, Fastify sync server and native iOS
  app: account-scoped habit and entry replication with revisions,
  last-writer-wins conflict resolution, tombstones, offline retry, Keychain
  session storage and Settings sign-in/create flows. Signing in restores synced
  habits after a reinstall; local-only use remains the default.
- Native iOS **Tally Today** widget **Layout** option for **Today Section** and
  **Square Grid** across small, medium and large sizes. Today Section uses a
  partial gradient progress ring and a matching **This week** section containing
  only weekly habits with weekly progress; Square Grid shows a seven-week
  activity heatmap. Existing tap-to-complete controls work in every layout.
- Native iOS reminder **Mark Done** notification action completes one step in
  place without undoing an already-completed habit or opening the app.
- JSON backup/restore now includes settings and iOS notification history,
  reconciles pending widget toggles before export and requests notification
  permission after import when reminders need it.

### Changed

- The iOS widget snapshot now stores seven weeks of daily counts, with legacy
  seven-day snapshot expansion, to back the Square Grid layout.
- iOS sideload installation guidance now leads with SideStore and documents
  AltStore, iloader and the optional app-only LiveContainer path.

## [1.4.1] - 2026-12-27

### Added

- Native iOS **Tally Today** Home Screen widget in small and medium sizes,
  backed by a shared App Group snapshot. The small widget completes the next
  unfinished habit with an action pill (advancing multi-count habits one step
  at a time and showing "All done today" when complete), and the medium widget
  toggles completion for today from each habit checkmark, including undo.
  Widget taps update the snapshot immediately and queue pending toggles that
  Tally replays into SwiftData on launch or foreground.
- Native iOS Notifications tab with an unread badge and local notification
  history, including permission guidance, unread rows, a Settings history link
  and tap-to-open habit routing. Foreground reminders present banners and are
  recorded in the inbox, and delivered notifications are synced when Tally
  opens or becomes active.

### Changed

- Native iOS reminders keep delivered notifications in Notification Center when
  Tally opens; only the app icon badge resets on activation.
- The sideload IPA release now ad-hoc signs Tally and the Tally Widgets
  extension with the shared App Group so AltStore and SideStore can discover
  and provision it.

### Fixed

- Rescheduling reminders no longer races with asynchronous cancellation and
  deletes newly scheduled notifications.

## [1.4.0] - 2026-12-22

### Added

- Original product landing page at `/` with the "Show up. Watch it add up."
  headline, an interactive today check-in demo, manifesto facts, a bento
  feature grid with CSS/SVG visuals, PWA and AltStore install options with
  source URL copy, a phone mockup, a header version pill linked to the release
  tag and technical docs links.
- Persistent habit reordering on the web/PWA with accessible up/down controls,
  matching iOS drag reordering and normalizing legacy sort order.

### Changed

- The Tally app now lives under `/app` so installed PWAs launch directly into
  the app; legacy `/habits/*`, `/stats` and `/settings` links redirect to their
  new paths.
- Added a MkDocs Material technical documentation site under `docs/`, built
  and deployed to GitHub Pages from `main` by `.github/workflows/pages.yml`,
  and validated by `mkdocs build --strict` in CI.
- Merged the former `tally-web` project into the main Tally repository next to
  the native iOS app under `ios/`, matching the Hubblarr monorepo layout: root
  PWA and Fastify sync server under `src/web` and `src/server`, shared `tests/`,
  and the SwiftUI app in `ios/` with XcodeGen and `ios-v*` releases.
- Aligned the web/PWA and native iOS app on the shared semantic version 1.4.0;
  web Settings and JSON exports now report the version from `package.json`.
- Aligned weekly habit behavior curve projections with iOS.
- Improved PWA responsiveness with resized icons, lazy-loaded chart routes and
  live-query data refresh.

### Fixed

- Hardened import validation, sync authentication, date-boundary calculations
  and reminder configuration based on security, performance and bug reviews.

## [1.0.0] - 2026-08-27

### Added

- Local-first web app/PWA porting the iOS habit model, contribution grids,
  statistics, theme system, reminder settings, JSON import/export and
  configurable day boundary.
- Self-hosted sync authentication foundation with Fastify, SQLite, Kysely,
  Argon2id-hashed sync codes and session management.

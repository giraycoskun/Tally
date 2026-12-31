# Tally - Habit Tracker

## Project Overview
Tally is a local-first habit tracker with an installable web app (PWA), a self-hosted sync authentication server and a native iOS app. The repository follows the Hubblarr monorepo layout: the web PWA and Fastify server live at the repository root, and the SwiftUI app lives under `ios/`.

## Tech Stack
- **Web:** React 18, TypeScript, Vite, React Router, Dexie (IndexedDB), Recharts, vite-plugin-pwa, Vitest
- **Server:** Fastify 5, TypeScript, SQLite (better-sqlite3), Kysely, Zod, Argon2id (`@node-rs/argon2`)
- **iOS:** SwiftUI, SwiftData, Swift Charts, UserNotifications, Swift 5, iOS 17.0+, XcodeGen project
- **Docs:** MkDocs Material, published to GitHub Pages
- **Node:** 24+

## Project Structure
```text
.
├── src/
│   ├── web/                      React PWA
│   │   ├── app/                  App shell and routing
│   │   ├── components/           Shared form, grid, icon and stat components
│   │   ├── features/habits/      Home, habit cards, detail workflow
│   │   ├── features/landing/     Product landing page, interactive demo and PWA/iOS install flow
│   │   ├── features/statistics/  Dashboard analytics
│   │   ├── features/settings/    Settings, import/export, reset, sync account UI
│   │   ├── db/                   Dexie database
│   │   ├── hooks/                Live data loading helpers
│   │   ├── models/               Habit, entry, settings and sync types
│   │   ├── services/             Habit logic, statistics, repository, reminders, sync auth
│   │   ├── theme/                Design tokens and CSS
│   │   └── utils/                Local-calendar date utilities
│   └── server/
│       ├── app.ts / index.ts     Fastify app and entry point
│       ├── auth/                 Credentials, schemas, service, routes
│       ├── config/               Environment loading
│       ├── db/                   SQLite, Kysely schema, migration runner
│       └── migrations/           SQL migrations
├── tests/                        Web tests plus tests/server
├── public/                       PWA assets and icons
├── ios/                          Native iOS app, see ios/README.md
│   ├── Tally/App/                App entry point and MainTabView
│   ├── Tally/Core/               Models, services, app version
│   ├── Tally/Design/             AppTheme and ContributionGridView
│   ├── Tally/Features/           Habits, Statistics, Settings
│   ├── Tally/Resources/          Assets.xcassets, Info.plist
│   ├── TallyTests/               Swift Testing unit tests
│   ├── TallyUITests/             XCUITest UI tests
│   ├── Tally.xcodeproj/          Generated Xcode project (committed)
│   ├── project.yml               XcodeGen project definition
│   ├── Version.xcconfig          Marketing version and build number
│   ├── altstore.json             AltStore/SideStore source
│   ├── altstore/                 Source icon and screenshots
│   └── scripts/                  Changelog and AltStore release helpers
├── docs/                         MkDocs Material technical documentation
├── mkdocs.yml / requirements-docs.txt
├── .github/workflows/            ci.yml, pages.yml (docs) and ios-release.yml
└── package.json, vite.config.ts, vitest.config.ts, tsconfig*.json, eslint.config.js
```

## Key Models

### iOS (SwiftData)
- `Habit`: `id`, `name`, `icon`, `colorHex`, `createdAt`, `frequency` (`HabitFrequency` `.daily`/`.weekly`), `targetPerWeek`, `dailyTarget`, `sortOrder`, reminder config (`reminderEnabled`, `reminderType` `.single`/`.periodic`, `reminderTime`, `reminderTimes`, periodic start/end/interval)
- `HabitEntry`: `id`, `date`, `completed`, `count`, `habit` (cascade delete)
- Computed on `Habit`: `currentStreak`, `longestStreak`, `completionRate`, `completionsThisWeek`, `weeklyProgress`, `totalCompletions`

### Web (IndexedDB via Dexie)
- `Habit`: same fields as iOS with string dates and `sortOrder`; entries embedded when loaded through `getHabitsWithEntries()`
- `HabitEntry`: `id`, `habitId`, `date`, `completed`, `count`
- `AppSettings`: `selectedTheme`, `daySwitchHour`, `notificationsEnabled`
- `DeviceProfile` and `SyncAccount`: local device id and session for the self-hosted sync server

## Key Features
- **Contribution grid** — responsive GitHub-style grid with tappable past days, sharing the habit color
- **Daily and weekly habits** — weekly targets 1–6x per week, multi-completion daily targets
- **Reminders** — single daily or periodic interval notifications on iOS; configuration and permission requests on the web
- **Home Screen widget (iOS)** — interactive "Tally Today" widget in small, medium and large sizes with Today Section and Square Grid layout options, gradient progress rings, a weekly This week section and tap-to-complete actions, backed by an App Group snapshot and queued toggle replay
- **Statistics** — streaks, completion rates, weekly progress, behavior strength curve, rankings and overall activity
- **Themes and day boundary** — five matte themes and a configurable day switch hour (0–6 AM)
- **JSON export/import** — shared iOS/web export structure
- **Sync auth server** — `src/server` provides register/login/logout/session endpoints with Argon2id sync-code hashes and hashed session tokens

## Common Patterns

### Web / Server
- Relative imports inside `src/web` and `src/server`; the web builds with Vite, the server bundles with tsup and runs with `npm start`.
- Database access in the web app goes through Dexie in `src/web/db/database.ts`; mutations go through `src/web/services/repository.ts` and refresh via `useLiveData`/`refresh()`.
- Date calculations use `src/web/utils/date.ts` and mirror the iOS day boundary rule: midnight day-marker dates are not shifted again.
- Server code uses NodeNext-style `.js` import suffixes; migrations live in `src/server/migrations` and run through `runMigrations`.
- Tests live in `tests/` (web) and `tests/server/` (server) and all run with `npm test`; server tests use in-memory SQLite, web repository tests use fake-indexeddb.

### iOS
- Use `@Bindable var habit: Habit` (not `let`) in subviews to observe model changes and keep UI in sync.
- After modifying SwiftData models, call `try? modelContext.save()` to persist immediately.
- Use `DateService.shared` for all date calculations to respect the configured day boundary.
- Regenerate the project after changing `ios/project.yml` or adding files: `cd ios && xcodegen generate`.
- Version bumps update `ios/Version.xcconfig` and `ios/CHANGELOG.md` before tagging `ios-vX.Y.Z`.

## Build & Run
Strictly follow these commands from the repository root.

Web / server:
```bash
npm install
npm run dev         # Vite PWA on :5173, sync API on :3000
npm test
npm run typecheck
npm run lint
npm run build       # dist/web and dist/server
npm start
```

Docs (MkDocs Material):
```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements-docs.txt
.venv/bin/mkdocs serve
.venv/bin/mkdocs build --strict
```

iOS:
```bash
cd ios
xcodegen generate
open Tally.xcodeproj
xcodebuild test -project Tally.xcodeproj -scheme Tally \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:TallyTests
```

## Known Considerations
1. **Notifications require permission** — the iOS app requests permission when reminders are configured; web notifications are capability-limited.
2. **Notifications cleared on app open** — badge reset and delivered notifications removed.
3. **Navigation bar** uses `.inline` display mode to prevent collapsing on scroll.
4. **Grid sizing** — both `ContributionGridView` and the overall activity grid use `GeometryReader` for responsive width.
5. **Day boundary** — configurable day switch hour (0–6 AM) in Settings. Use `DateService.shared` (iOS) or `src/web/utils/date.ts` (web).
6. **Sync server is auth-only** — connecting a sync account does not yet sync habit data; web data remains in local IndexedDB and iOS data in local SwiftData.
7. **Release tags** — both clients share one semantic version (`package.json` and `ios/Version.xcconfig`); web/server use `vX.Y.Z`; native iOS uses `ios-vX.Y.Z`. The AltStore source is `ios/altstore.json`.
8. **Assets and paths** — iOS sources belong under `ios/Tally` by layer/feature, shared app/widget code under `ios/Shared`, and widget extension code under `ios/TallyWidgets`; add new files with `xcodegen generate`.
9. **Widget data sharing** — the app writes `widget-snapshot.json` into `group.giraycoskun.dev.Tally`; `TallyAppGroup` resolves renamed App Groups after AltStore/SideStore re-signing. Republish the snapshot via `WidgetSnapshotPublisher.publish(context:)` after new habit mutation paths. Widget buttons run `TallyWidgetToggleIntent` in the extension, mutate the snapshot immediately and queue pending toggles that `WidgetSnapshotPublisher.reconcilePendingToggles(context:)` replays into SwiftData on launch/foreground.

## Future Improvements
- [x] Interactive widget controls for quick completion
- [ ] iCloud sync
- [ ] Habit data sync between web/iOS and the self-hosted server
- [ ] Habit categories/groups
- [ ] Custom reminder sounds
- [ ] Habit templates
- [ ] Apple Watch companion app
- [ ] Web push notifications from the self-hosted server

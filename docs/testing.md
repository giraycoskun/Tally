# Testing

Tally has separate test suites for the web/server TypeScript code and the native iOS app, plus a strict documentation build. All suites run locally without external services.

## Web and server tests

```bash
npm test           # Vitest run, all web and server tests
npm run test:watch # watch mode
npm run typecheck
npm run lint
```

Vitest is configured in `vitest.config.ts` with `environment: "node"`, `tests/**/*.test.ts` and `tests/setup.ts`. Setup loads `@testing-library/jest-dom/vitest` and `fake-indexeddb/auto` so Dexie repositories run against an in-memory IndexedDB implementation in Node.

### Suites

| File | Tests | Coverage |
| --- | --- | --- |
| `tests/habitLogic.test.ts` | 13 | Day-boundary effective dates, daily target toggling, daily and weekly streaks, completion rate caps and effective days, non-positive weekly targets, contribution grid generation, duplicate-day grid semantics, app statistics, weekly behavior curve projection |
| `tests/repository.test.ts` | 6 | Settings persistence in IndexedDB, habit creation/toggling/deleting with cascaded entries, explicit reorder persistence, legacy shared sort-order normalization by creation date, serialized overlapping toggles and increments |
| `tests/exportService.test.ts` | 8 | Shared package version stamping on exports, full round trip of habits, ordering, entries and settings into an empty database, legacy exports without settings preserving preferences, atomic rejection of invalid settings and imports, uppercase iOS UUID matching and lowercase canonical storage, malformed fields and collection bounds |
| `tests/syncAuthService.test.ts` | 4 | Client disconnect behavior: confirmed logout deletes local account, `401` treated as disconnected, unreachable server keeps local account, explicit `forceLocal` fallback |
| `tests/syncService.test.ts` | 8 | Web sync client against the real Fastify app through a fetch bridge and fake IndexedDB: first-connection merge with server data, bidirectional updates and fresh reconnect restore, offline edits/deletions retried later, deletion tombstones, conflict resolution and local-newer preservation, account-mismatch block plus explicit replacement preserving the other account, reset propagation and device-local preference separation |
| `tests/server/auth.test.ts` | 10 | Username normalization, registration and one-time sync code, case-insensitive duplicate and race handling, registration disable flag, per-source registration limit and concurrency cap, login plus authenticated session listing/logout, per-source failure isolation, trusted vs untrusted `X-Forwarded-For` |
| `tests/server/sync.test.ts` | 8 | Sync authentication/validation (including omitted optional reminder dates), push/pull records, incremental cursors and full resync when cursor is ahead, idempotent retransmission, last-writer-wins and device-id tie-break conflicts, tombstone propagation and newer-edit resurrection, strict account isolation |
| `tests/server/health.test.ts` | 1 | `/api/health` response with migrated in-memory SQLite |

Total at this revision: **58 tests across 8 files**.

### Test patterns

- Repository and export tests clear the Dexie tables in `beforeEach` and use the real repository/service functions; sync web tests also clear `syncState`, `syncTombstones`, devices and accounts and route global `fetch` to `app.inject` so client and server run together in-process.
- Server tests create `openDatabase(":memory:")`, run `runMigrations(database)`, build Fastify with `logger: false`, inject requests with `app.inject(...)` and close both app and database in `afterEach`.
- Registration limits can be overridden through `BuildServerOptions.registrationLimits` to test windows and concurrency deterministically.
- Sync client tests stub global `fetch` with `vi.stubGlobal` and restore with `vi.unstubAllGlobals()`.
- The Vitest config injects `__APP_VERSION__` from `package.json` through `define`, so `exportService.ts` works in tests.

## iOS tests

```bash
xcodebuild test \
  -project ios/Tally.xcodeproj \
  -scheme Tally \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -only-testing:TallyTests
```

Drop `-only-testing:TallyTests` to also run `TallyUITests`. At this revision the iOS suite contains **132 test cases** across unit and UI targets (102 unit tests and 30 UI tests, 33 UI test executions including launch variants).

### Unit tests (`ios/TallyTests`)

Uses Swift Testing (`@Suite`, `@Test`, `#expect`) with in-memory SwiftData containers where persistence is needed:

| File | Coverage |
| --- | --- |
| `ColorExtensionTests.swift` | Hex color parsing including whitespace and invalid values, common habit colors |
| `ThemeColorTests.swift` | Theme enum cases, identifiers, palette colors and preview color |
| `DateServiceTests.swift` | Midnight day-marker guard, pre/post-boundary effective dates, week/day starts, boundary setting changes |
| `HabitEnumsTests.swift` | `HabitFrequency`, `ReminderType` and frequency raw values, descriptions, Codable round trips |
| `HabitDateBoundaryTests.swift` | Entry creation and toggling across boundaries, duplicate-entry prevention, streaks, weekly progress, completion rates, per-habit isolation, day index duplicate semantics, history preservation after boundary changes |
| `NotificationServiceTests.swift` | Periodic hour range/interval termination, reminders enabled default, disabled setting, completed habit scheduling tomorrow's reminder, import notification-permission prompt conditions, habit-id parsing from current and legacy identifiers, Mark Done category/action registration, multi-count increments, weekly completion, effective-day boundary handling, persistence and no-undo behavior, notification inbox deduplication, unread/read state, persistence and 100-record cap, restored-history merge preserving existing read state and deduplicating |
| `ExportServiceTests.swift` | JSON encoding/decoding, app version stamping, ISO date format, fractional-second web exports, clean-install round trip of habits, ordering, completion history, reminders, settings and notification history, legacy exports preserving preferences/history, pending widget toggle reconciliation before export, validation rejects for non-positive targets/intervals and invalid ids/counts/enums/settings/history, explicit vs missing sort order, export file cleanup, import merge and returned habit list, Equatable behavior |
| `WidgetTests.swift` | Daily/weekly widget progress, configured day-switch rollover without app launch, weekly reset, Today and weekly section progress summaries, seven-week activity-grid alignment and future-day flags, empty grid state, legacy seven-day snapshot rendering/expansion, interactive toggle rules, stale seven-week-window shifts, legacy snapshot decoding, pending-toggle reconciliation into SwiftData, renamed App Group resolution for AltStore/SideStore, provisioning-profile parsing, SwiftData-to-snapshot projection and snapshot store round trips/version rejection |
| `SyncServiceTests.swift` | 5 tests: sync state/tombstone persistence and clearing; signed-in merge of local and remote records, delta push of only changes and remote deletion application; conflict resolution that keeps newer local edits and accepts newer remote edits; account mismatch pausing sync and explicit local replacement; local deletion tombstone upload and clearing. Uses an injected transport, temporary state file, in-memory account store and SwiftData container. |

### UI tests (`ios/TallyUITests`)

XCTest launches the app with `--uitesting`, which makes `TallyApp` use an in-memory SwiftData store and skips debug sample data seeding. Tests cover tab navigation including the Notifications tab, Add Habit form validation, frequency picker and reminder toggle, creating a habit, opening habit detail, edit sheet, statistics, settings rows including the Notification History entry, day boundary picker, notification toggle, export/reset controls, reset confirmation and cancel, and theme picker presence. UI tests are slower than unit tests because each test launches the simulator app.

## Documentation validation

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements-docs.txt
.venv/bin/mkdocs build --strict
```

`mkdocs.yml` sets `strict: true`, so missing nav pages, broken internal links, invalid assets and malformed configuration fail the build. To preview locally:

```bash
.venv/bin/mkdocs serve
```

## CI workflows

| Workflow | Trigger | Jobs |
| --- | --- | --- |
| `.github/workflows/ci.yml` | Push to `main`, PRs to `main`/`dev`, manual dispatch, `workflow_call` | **verify**: `npm ci`, typecheck, lint, tests, build, `npm audit --omit=dev`; **docs**: Python 3.12, install `requirements-docs.txt`, `mkdocs build --strict` |
| `.github/workflows/pages.yml` | Push to `main`, manual dispatch | Build Material docs with Python 3.12 and deploy the `site` artifact to GitHub Pages |
| `.github/workflows/ios-release.yml` | `ios-v*.*.*` tags, manual dispatch with an existing tag | Validate tag/version/changelog, regenerate project, run `TallyTests`, archive unsigned app, ad-hoc sign app and widget with the App Group, package/verify IPA, update AltSource-compatible source, stage and publish GitHub release |

There is no macOS CI job on pull requests, so run the iOS test suite locally before changing Swift code or models. Local verification before releasing should cover web typecheck/lint/tests/build/audit, the full iOS test suite, and `mkdocs build --strict` when docs change.

## Adding tests

- Put web and server tests under `tests/` with the `.test.ts` suffix.
- Add pure logic tests to `habitLogic.test.ts` or `statistics` coverage; add persistence behavior to `repository.test.ts`; add export/import compatibility rules to `exportService.test.ts`.
- Add server endpoint tests with `app.inject` and in-memory SQLite. Prefer asserting status codes and response shapes for both success and failure paths.
- Add Swift Testing cases to the matching file under `ios/TallyTests/`; use `ModelConfiguration(isStoredInMemoryOnly: true)` for SwiftData tests. Add XCUITest coverage only for user flows that unit tests cannot capture.
- Keep docs links pointing to existing documentation files and verify with `mkdocs build --strict`.

# Architecture

## Monorepo layout

```text
.
├── src/
│   ├── web/                      React PWA
│   │   ├── app/                  App shell, routes and legacy redirects
│   │   ├── components/           ContributionGrid, HabitForm, StatCard, SymbolIcon
│   │   ├── features/
│   │   │   ├── habits/           Home, habit cards, detail workflow
│   │   │   ├── landing/          Landing page, interactive demo and install prompt
│   │   │   ├── settings/         Settings, import/export, reset, sync account UI
│   │   │   └── statistics/       Dashboard analytics
│   │   ├── db/                   Dexie database and settings helpers
│   │   ├── hooks/                Live data loading, day-boundary clock
│   │   ├── models/               Habit, entry, settings, device and sync types
│   │   ├── services/             Habit logic, statistics, repository, export, reminders, sync auth
│   │   ├── theme/                Theme palettes and global CSS
│   │   └── utils/                Local-calendar date helpers
│   └── server/                   Fastify sync auth server
│       ├── app.ts / index.ts     Server factory and process entry point
│       ├── auth/                 Credentials, schemas, service and routes
│       ├── config/               Zod environment loading
│       ├── db/                   SQLite handle, Kysely schema and migration runner
│       └── migrations/           SQL migrations
├── tests/                        Web and server Vitest suites
├── public/                       PWA icon and favicon assets
├── ios/                          Native SwiftUI app and XcodeGen project
├── docs/                         MkDocs Material technical documentation
├── mkdocs.yml / requirements-docs.txt
├── .github/workflows/            CI, iOS release and GitHub Pages docs workflows
└── package.json / vite.config.ts / vitest.config.ts / tsconfig*.json
```

## System overview

```mermaid
flowchart LR
    subgraph Browser["Browser / installed PWA"]
        LANDING["LandingPage<br/>/"]
        APP["React app shell<br/>/app"]
        DEXIE["Dexie / IndexedDB<br/>tally-web"]
        LANDING --> APP
        APP --> DEXIE
    end
    subgraph Server["Self-hosted server"]
        FASTIFY["Fastify /api"]
        SQLITE["SQLite<br/>users · devices · sessions · login_attempts"]
        FASTIFY --> SQLITE
    end
    APP -->|"optional sync auth (same-origin /api)"| FASTIFY
    subgraph Device["iOS 17+ device"]
        SWIFTUI["SwiftUI app"]
        SWIFTDATA["SwiftData store"]
        SWIFTUI --> SWIFTDATA
    end
    DEXIE <-->|"JSON export / import"| SWIFTDATA
```

Tally is local-first on purpose:

- **The PWA owns its data.** Habits, entries, settings and sync account state live in IndexedDB. The sync server never receives habit data.
- **The iOS app owns its data.** Habits and entries live in SwiftData on device and the app makes no network calls.
- **The server is an auth foundation.** It manages users, devices, sessions and login attempts so habit-data sync can be added later without changing credential handling.
- **Both clients share one data contract.** The habit fields, day-boundary rules, statistics semantics and JSON export shape are mirrored between TypeScript and Swift.

## Routing and app shell

The React entry point (`src/web/main.tsx`) registers the service worker and mounts `App` inside `BrowserRouter`.

`App` uses `useTallyData()` to subscribe to Dexie live queries and apply the selected theme to CSS variables. Routing is split between public and app layouts:

| Path | Component | Notes |
| --- | --- | --- |
| `/` | `LandingPage` | Public product landing page: interactive demo, manifesto, bento features, PWA/iOS install options; no app bottom tabs |
| `/app` | `HomeView` | Inside `.app-shell` with bottom navigation |
| `/app/habits/:id` | Lazy `HabitDetailView` | Habit detail and editing |
| `/app/stats` | Lazy `StatisticsView` | Dashboard analytics with Recharts |
| `/app/settings` | `SettingsView` | Preferences, import/export, sync account |
| `/habits/:id` | Redirect | To `/app/habits/:id` |
| `/stats`, `/settings` | Redirect | To `/app/stats`, `/app/settings` |
| `*` | Redirect | To `/app` |

The landing page is the only route that bypasses the app loading screen. Data loading still starts in the background so the selected theme is applied when the database opens.

## Web request and data flow

```mermaid
sequenceDiagram
    participant UI as React views
    participant Hook as useTallyData
    participant Repo as repository.ts
    participant DB as Dexie / IndexedDB
    UI->>Hook: render with habits, settings, syncAccount, refresh
    Hook->>DB: liveQuery(getHabitsWithEntries) + settings + syncAccount
    DB-->>Hook: emitted snapshot
    Hook-->>UI: re-render on writes
    UI->>Repo: createHabit / updateHabit / toggleHabitDate / reorderHabits / deleteHabit
    Repo->>DB: transaction
    DB-->>Hook: liveQuery update
```

- `liveQuery` subscriptions replace polling. A focus/visibility listener and a timer scheduled for the next day-boundary refresh `clockTick` so date-based UI updates while the app stays open.
- `refresh()` re-reads settings, habits and the sync account after auth and settings actions.
- `useTallyData` calls `ensureInitialSortOrder()` when habits load, normalizing legacy habits that all share one sort order by `createdAt`.
- The sync auth client in `src/web/services/syncAuthService.ts` sends same-origin `/api/auth/*` requests with a bearer token from the local `syncAccount` record.

## Server request flow

```mermaid
sequenceDiagram
    participant Client as PWA sync account UI
    participant Routes as Fastify auth routes
    participant Service as auth/service.ts
    participant DB as SQLite (Kysely)
    Client->>Routes: POST /api/auth/register or /login
    Routes->>Routes: Zod validation + registration/login rate limits
    Routes->>Service: registerUser / loginUser
    Service->>DB: insert user, device, session / check sync code hash
    DB-->>Service: rows
    Service-->>Client: user + session (+ one-time sync code on register)
    Client->>Routes: GET /api/auth/sessions with Bearer token
    Routes->>Service: authenticateToken
    Service->>DB: lookup SHA-256 token hash, check expiry and revocation
```

The server factory in `src/server/app.ts` registers health and auth routes. `src/server/index.ts` loads environment config, opens SQLite, runs pending migrations, starts Fastify and closes cleanly on `SIGINT`/`SIGTERM`.

## Shared behavioral rules

### Day boundary

Both clients support a day switch hour from 0 to 6 AM. A check-in made after midnight but before the configured boundary counts toward the previous day.

- Web: `src/web/utils/date.ts` (`effectiveDate`, `startOfEffectiveDay`, `startOfEffectiveWeek`, `toStoredDay`).
- iOS: `DateService.shared` in `ios/Tally/Core/DateService.swift`.

Midnight day-marker dates are not shifted a second time. Weeks start on Sunday in both implementations.

### Habit completion

- A **daily** habit tracks `count` up to `dailyTarget`. Tapping cycles the count up; tapping again at the target resets it to 0. Completion requires `count >= dailyTarget`.
- A **weekly** habit toggles a single completion per day and counts completions within the current Sunday-based week against `targetPerWeek`.
- Old or imported entries without a positive count fall back to `completed ? 1 : 0`.

### Ordering

Habits carry an integer `sortOrder`. New habits receive `max(sortOrder) + 1`. Both clients support reordering:

- iOS uses SwiftUI drag and drop (`onDrag`/`onDrop` with `HabitDropDelegate`), persisting sequential sort order and normalizing all-equal legacy order by creation date.
- Web uses accessible move up/down buttons on habit cards, persists sequential sort order through `reorderHabits`, and normalizes legacy all-equal order in `ensureInitialSortOrder`.

### Versioning

`package.json`, `package-lock.json` and `ios/Version.xcconfig` share one semantic version number. Web builds inject `package.json` version through Vite `define` as `__APP_VERSION__`, used by Settings and JSON exports. iOS reads `CFBundleShortVersionString` through `AppVersion`. See [Deployment and releases](deployment.md).

## Boundaries and extension points

- **Habit sync is not implemented.** Adding it means defining habit/entry endpoints on the server, conflict rules and client replication. The existing auth session and device tables are the starting point.
- **Reminder delivery differs by platform.** iOS has native scheduling; the web stores plans and requests permission, without durable background scheduling.
- **Export/import is the cross-device bridge.** Keep `src/web/services/exportService.ts` and `ios/Tally/Core/ExportService.swift` aligned when adding habit fields.
- **Docs are part of CI.** `mkdocs build --strict` runs in `ci.yml` and `pages.yml`.

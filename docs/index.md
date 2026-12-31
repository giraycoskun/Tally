# Tally

**A local-first habit tracker with an installable PWA, optional self-hosted account sync and a native SwiftUI app for iOS.**

Tally records daily and weekly habits, shows progress with GitHub-style contribution grids, and turns check-ins into streaks, rankings and a behavior strength curve. Habits live on the device in IndexedDB (web) or SwiftData (iOS) and work offline without an account. Connecting a sync account on the self-hosted server syncs habits and completion history between the PWA and iOS, including restore after reinstall.

[Repository](https://github.com/giraycoskun/Tally){ .md-button target="_blank" rel="noopener" }
[Getting started](getting-started.md){ .md-button .md-button--primary }

!!! info "Documentation site"

    These technical docs are built with Material for MkDocs from `docs/` and deployed to GitHub Pages by `.github/workflows/pages.yml` on every push to `main`.

    Local URL: `https://giraycoskun.github.io/Tally/`

## Clients and services

```mermaid
flowchart TB
    LANDING["Landing page<br/>/"] --> PWA["Installable PWA<br/>/app"]
    PWA --> DB["Browser IndexedDB<br/>Dexie: habits, entries, settings, sync account"]
    PWA -->|"optional /api auth + /api/sync"| SERVER["Fastify sync server<br/>Argon2id sync codes · hashed session tokens · account sync"]
    SERVER --> SQLITE["SQLite via Kysely<br/>users, devices, sessions, sync records"]
    IOS["Native iOS app<br/>SwiftUI + SwiftData"] --> IOSDB["On-device SwiftData"]
    IOS -->|"optional HTTPS auth + /api/sync"| SERVER
    IOS <-->|"JSON export / import"| PWA
```

| Part | Location | Stack | Responsibility |
| --- | --- | --- | --- |
| Web landing page | `src/web/features/landing/` | React + Vite | Public entry at `/`, interactive today demo, bento feature overview, PWA/iOS install options and docs links |
| Web app / PWA | `src/web/` | React 18, React Router, Dexie, Recharts, vite-plugin-pwa | Local-first habit tracking, statistics, themes, export/import, sync account UI |
| Sync server | `src/server/` | Fastify 5, TypeScript, SQLite, Kysely, Zod, `@node-rs/argon2` | Register, login, sessions, health check, account-scoped habit sync with revisions and tombstones |
| Native iOS app | `ios/` | SwiftUI, SwiftData, Swift Charts, UserNotifications, XcodeGen | Offline native client sharing the habit model, themes and export format |
| Tests | `tests/`, `ios/TallyTests/`, `ios/TallyUITests/` | Vitest, Swift Testing, XCUITest | Web, server, persistence, export and iOS coverage |
| Technical docs | `docs/`, `mkdocs.yml` | MkDocs Material | Documentation published at GitHub Pages |

## What works today

- **Habits and entries:** daily habits with multi-step targets, weekly habits with targets from 1 to 6 per week, custom icons and colors, and persistent ordering.
- **Contribution grids:** responsive GitHub-style grids per habit and for overall activity, with tappable past days on the detail screen.
- **Statistics:** current and longest streaks, completion rates, weekly progress, weekly chart, rankings, overall activity and a behavior strength curve with ideal and projected lines.
- **Shared behavioral rules:** effective-day calculation, Sunday-based weeks, day boundary from midnight to 6 AM, and compatible JSON export/import between web and iOS.
- **Themes:** five matte palettes shared by both clients: Purple, Blue, Green, Orange and Teal.
- **Reminders:** once-a-day or periodic interval configuration. Native iOS schedules local notifications; the PWA stores settings and requests browser permission where supported.
- **Home Screen widget (iOS):** `Tally Today` in small, medium and large sizes, with configurable **Today Section** and **Square Grid** layouts, a partial gradient progress ring, seven-week activity grid, weekly **This week** section and tap-to-complete buttons that update the widget immediately and save to Tally when the app opens.
- **PWA:** installable manifest, standalone display, offline app shell, service worker precaching, update registration and `/app` as the installed start URL.
- **Optional account sync:** username plus one-time sync code registration, Argon2id-hashed codes, SHA-256-hashed session tokens, session management, rate-limited login; Settings on both PWA and iOS can create or connect an account, sync habits/entries/tombstones, show status and restore data after reinstall. Session credentials and device-only preferences stay separate from synced data.
- **iOS distribution:** ad-hoc signed sideload IPA via SideStore, with AltStore and iloader as alternative installers, `ios-vX.Y.Z` release tags and an AltSource-compatible source JSON (`ios/altstore.json`); an optional LiveContainer guest path is app-only.

## Current limits

- Sync is account-scoped and assumes honest server operation: data is not end-to-end encrypted, and conflicts resolve by client mutation timestamp (`updatedAt`) with deterministic device-id tie-break. Local account mismatch requires explicit local replacement; disconnecting keeps local data on device.
- Web reminders cannot schedule durable background notifications like iOS local notifications. The web app preserves reminder configuration and requests permission rather than faking unsupported scheduling.
- Theme, day boundary, reminder preferences/permissions, notification history and widget placement are device-only and do not sync. iOS sync requires entering a reachable server URL and signing in with the sync code; local HTTP testing is allowed, production should use HTTPS.
- The iOS app has a Home Screen-only widget in small, medium and large sizes with tap-to-complete controls and a **Layout** option (**Today Section** or **Square Grid**); it has no Lock Screen accessories, Siri-discoverable App Intents or APNs. Free provisioning through SideStore, AltStore or iloader requires a seven-day refresh and keeping the `Tally Widgets` extension enabled. LiveContainer guest apps cannot use app extensions or widgets or receive guest App Group entitlements, so **Tally Today** requires a direct SideStore, AltStore or iloader installation.

## Documentation map

- [Getting started](getting-started.md): requirements, local setup, environment variables, build and PWA install.
- [Architecture](architecture.md): repository layout, request flows, routing and shared rules.
- [Web PWA](web-pwa.md): routes, IndexedDB, live data, habit logic, statistics, landing page and offline behavior.
- [Data model](data-model.md): TypeScript and SwiftData models, export format, validation and compatibility.
- [Sync server](sync-server.md): Fastify app, SQLite schema, migrations, authentication, sync protocol, conflicts, setup and restore.
- [API reference](api.md): endpoints, payloads, status codes and examples.
- [Native iOS](native-ios.md): SwiftUI structure, SwiftData, notifications, export/import, testing and sideload distribution.
- [Security](security.md): trust boundaries, controls, deployment checklist and limitations.
- [Testing](testing.md): test suites, commands and CI coverage.
- [Deployment and releases](deployment.md): self-hosting, shared versioning, release tags, iOS workflow and GitHub Pages.

## License

Tally is open source under the MIT License. See the repository `LICENSE` and `README.md` for details.

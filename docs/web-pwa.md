# Web PWA

The web client in `src/web/` is a React 18 single-page application built with Vite and packaged as an installable Progressive Web App by `vite-plugin-pwa`.

## Stack and entry points

| Area | Files | Notes |
| --- | --- | --- |
| Entry | `src/web/main.tsx`, `index.html` | Mounts React inside `BrowserRouter`, registers the service worker with `registerSW({ immediate: true })` |
| Routing and shell | `src/web/app/App.tsx` | Landing page at `/`, app shell and bottom tabs under `/app`, legacy redirects |
| Landing page | `src/web/features/landing/LandingPage.tsx` | Hero, live preview, features, daily loop, install prompt and footer |
| Habits | `src/web/features/habits/` | `HomeView`, `HabitCard`, `HabitDetailView` |
| Statistics | `src/web/features/statistics/StatisticsView.tsx` | Summary cards, weekly chart, rankings and overall grid |
| Settings | `src/web/features/settings/SettingsView.tsx` | Theme, day boundary, notifications, data, sync account, feedback and reset |
| Components | `src/web/components/` | `ContributionGrid`, `HabitForm`, `StatCard`, `SymbolIcon` |
| Persistence | `src/web/db/database.ts`, `src/web/services/repository.ts` | Dexie schema and mutations |
| Domain logic | `src/web/services/habitLogic.ts`, `statistics.ts`, `exportService.ts`, `reminderService.ts` | Pure calculations, validation and platform capabilities |
| Sync auth client | `src/web/services/syncAuthService.ts` | Calls `/api/auth/*` and stores the current account |
| Theme | `src/web/theme/theme.ts`, `styles.css` | Palette tokens and responsive styles |

## Rendering, data loading and refresh

`useTallyData()` in `src/web/hooks/useLiveData.ts` owns the app-level state:

- `liveQuery` subscriptions read `getHabitsWithEntries()`, the `settings` document and the single `syncAccount` document.
- `loading` stays true until habits, settings and sync account have emitted at least once.
- A day-boundary timer schedules a `clockTick` update at the next occurrence of `daySwitchHour`, so date-derived UI advances at midnight or the configured boundary.
- `focus` and `visibilitychange` listeners bump the clock when the app returns to the foreground.
- `refresh()` manually re-reads settings, habits and the sync account after settings edits, imports and auth actions. Writes also trigger live-query updates.

`getHabitsWithEntries()` orders habits by `sortOrder` and attaches entries using a `habitId` map. `ensureSettings()` writes `defaultSettings` on first use.

## IndexedDB schema

`TallyDatabase` (database name `tally-web`) uses Dexie schema versions 1 to 3. Version 3 defines:

| Table | Primary key | Indexes |
| --- | --- | --- |
| `habits` | `id` | `sortOrder`, `createdAt` |
| `entries` | `id` | `habitId`, `[habitId+date]`, `date` |
| `settings` | `id` | Single record with id `"settings"` |
| `devices` | `id` | Single device profile with id `"device"` |
| `syncAccount` | `id` | Current account with id `"sync"` |

Version 2 lived alongside an early `auth` table; version 3 replaced it with `devices` and `syncAccount`.

### Repository operations

`src/web/services/repository.ts` exposes the mutation surface:

- `createHabit(values)` assigns a random UUID, `createdAt`, reminder configuration and `sortOrder = max + 1`.
- `updateHabit(habit, values)` updates editable fields while preserving id, creation time, sort order and entries.
- `deleteHabit(id)` deletes entries and the habit in one read/write transaction.
- `toggleHabitDate(habit, date, daySwitchHour)` runs in a transaction, re-reads the current habit and entries, computes the toggle and creates or updates the entry. Overlapping clicks serialize instead of creating duplicate day entries.
- `reorderHabits(ids)` writes sequential `sortOrder` values in one transaction.
- `ensureInitialSortOrder()` normalizes legacy data where every habit shares the same sort order by sorting on `createdAt`. If only one unique order exists and it is already sequential, it does nothing, avoiding live-query loops.
- `resetAllData()` clears entries and habits.

## Habit logic and statistics

### Daily and weekly habits

`src/web/services/habitLogic.ts` contains the calculations shared by the views and tests:

- `normalizedCount(entry)` returns `count` when positive, otherwise `1` for completed legacy entries and `0` otherwise.
- `toggleCompletion(...)` increments daily habits up to `dailyTarget`, resets to 0 at the target, and toggles weekly habits between completed (`count = 1`) and incomplete (`count = 0`).
- `completionCountOn`, `isCompletedOn` and `completionProgressOn` resolve dates through the configured day boundary. Daily progress is `count / dailyTarget` capped at 1; weekly progress is 1 when the day is completed.
- `completionsThisWeek` sums completion counts from the Sunday-based effective week start through today.
- `currentStreak`:
  - Daily: consecutive completed days ending on the current effective day.
  - Weekly: consecutive weeks whose completion total meets `targetPerWeek`.
- `longestStreak`:
  - Daily: longest run of distinct completed days.
  - Weekly: longest run of weeks meeting the target from the first completed entry through today.
- `completionRate`:
  - Daily: total completions divided by `(daysSinceCreation + 1) * dailyTarget`, capped at 100%.
  - Weekly: within the creation week, progress toward that week's target; afterwards total completions divided by `(completedWeeks + 1) * target`, capped at 100%. Non-positive targets return 0 without dividing or looping.

### Dashboard statistics

`src/web/services/statistics.ts` provides:

- `lastSevenDaySummary` for the home screen's seven-day strip.
- `weeklyData`, `totalWeeklyTarget` and `appStats` for the Statistics dashboard: total completions, average completion rate, best streak, habits completed today, weekly target/completions/ratio, four-week average, 30-day consistency and habit rankings sorted by completion rate.
- `contributionGridForHabit` builds week columns from the configured week start, computing count, progress, completed, future and today flags for every cell.
- `overallContributionGrid` averages progress across habits for each day.
- `actualStrengthHistory` and `behaviorCurve` implement the behavior strength model:
  - Daily actual strength: gain rate `0.045` on target days, decay rate `0.08` with `(1 - strength * 0.7)` modulation on missed days after day 0.
  - Weekly actual strength: evaluated at week boundaries with gain rate `0.12`, base decay `0.15`, partial credit for completions toward the target, and a current-week display bonus.
  - Ideal curve: Mitscherlich-style asymptotic curve over 66 days (`k = -ln(0.05) / 66`).
  - Projection: 14 days beyond the current day, minimum 100-day window; daily projection uses completion rate with the same gain/decay constants; weekly projection applies expected gain and decay at week boundaries using average completions per week.
- `idealStrength` is exported for reuse.

### Contribution grid component

`src/web/components/ContributionGrid.tsx` measures its container with `ResizeObserver`:

- Compact grids render 7 to 28 weeks; full grids render 12 to 42 weeks based on available width.
- Cell size adapts between 10 and 15 pixels (10 to 13 compact), with 2 or 3 pixel gaps.
- The container uses `role="grid"` and cells are labeled buttons with localized date/count labels. Past cells call `onDateTap` when provided; future cells are disabled.
- Weekly habits outline weeks that met the target. Daily habits use partial fill intensity for multi-step targets.

## Views and features

### Landing page (`/`)

`LandingPage` is styled in Tally's theme tokens and mirrors the structure of the Hubblarr product landing page:

- **Top bar:** app icon and wordmark, `package.json` version pill, and a "Go to Technical Docs" pill linking to the published MkDocs site.
- **Hero:** local-first eyebrow, "Free & open source" tag, product headline and description, primary **Open Tally** CTA to `/app`, **Install app** CTA and **Self host** link to the deployment docs, followed by a 2x2 highlight grid (local-first storage, daily/weekly goals, progress analytics, PWA + native iOS).
- **Client install cards:** side-by-side cards for the installable PWA (steps, install button, PWA docs link) and iOS via AltStore (source URL, source JSON, IPA releases and self-signing guide). Keyboard-visible links and a small install-flow diagram show both paths ending in local-first on-device storage with optional sync auth.
- **Capability groups:** four grouped sections (Tracking, Insights, Personalization, Platform) with four items each and colored group icons, describing habits, targets, grids, streaks, behavior curve, themes, day boundary, reminders, JSON export/import, PWA, native iOS, sync auth and local storage.
- **Screenshot gallery:** rotating carousel of three real PWA screenshots and two native iOS screenshots from `public/screenshots/`, with previous/next controls, play/pause toggle, clickable thumbnails, hover/focus pause, reduced-motion support and slide captions.
- **Footer:** copyright, GitHub, LinkedIn, email and technical docs links plus an as-is/open-source note.
- **Install prompt:** `useInstallPrompt()` captures `beforeinstallprompt`, calls `prompt()`, tracks `appinstalled` and standalone display mode via `matchMedia("(display-mode: standalone)")`. When no native prompt is available, the hero button scrolls to the client cards and the PWA card install button shows browser or iOS instructions.

Screenshots for the gallery live in `public/screenshots/` (`web-home.webp`, `web-stats.webp`, `web-detail.webp`, `ios-home.png`, `ios-stats.png`). The Workbox precache glob includes `webp` so they are available offline with the rest of the app shell.

### Home (`/app`)

- Last 7 Days summary strip.
- Today panel with completed count and quick-complete buttons for every habit.
- Habit cards with icon, frequency label, streak/rate/target metadata, compact contribution grid, complete button and accessible move up/down controls. Reordering persists sequential `sortOrder`.
- Overall Activity contribution grid across all habits.
- Empty state and the add-habit sheet (`HabitForm`).

### Habit detail (`/app/habits/:id`)

- Hero with icon, frequency pill, creation date and primary complete button.
- Weekly progress panel for weekly habits.
- Six stat cards: current streak, longest streak, completion rate, total completions, last 7 days and last 4 weeks.
- Recharts behavior curve with ideal, actual and projected series plus current strength.
- Reminder summary from `reminderService.ts`.
- Tappable full contribution grid, recent activity list (creation plus latest six completions), edit sheet and delete confirmation.
- Back and delete navigation target `/app`.

### Statistics (`/app/stats`)

Lazy-loaded route. Shows six summary cards (Today, Total Completions, Avg. Completion, 4W Avg, Best Streak, Consistency 30d), This Week chart with goal reference line, Habit Rankings with completion bars, Overall Activity grid and a local-data note.

### Settings (`/app/settings`)

- **Appearance:** five theme dots (`Purple`, `Blue`, `Green`, `Orange`, `Teal`), stored in settings and applied immediately to CSS variables.
- **Day Boundary:** day switch hour from midnight to 6 AM.
- **Notifications:** enable/disable reminders, request browser permission and show capability limits from `reminderService.ts`.
- **Data:** JSON export download and JSON import with validation errors; reset confirmation.
- **About:** version from `__APP_VERSION__`, habit count and total entry count.
- **Sync:** create or connect a sync account, display the one-time sync code, list sessions, revoke sessions, refresh sessions and disconnect locally or remotely.
- **Feedback:** mailto link and App Store link.
- **Reset All Data:** confirmation modal that clears IndexedDB.

## Themes

`src/web/theme/theme.ts` defines matching color tokens for both clients:

| Theme | Surface | Dark | Card | Medium | Light | Accent | Primary |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Purple | `#1F1B2E` | `#2A2438` | `#352F44` | `#3D3552` | `#B8A9D9` | `#C4B5E0` | `#9B8AC4` |
| Blue | `#1B1F2E` | `#242A38` | `#2F3544` | `#353D52` | `#A9B8D9` | `#B5C4E0` | `#8A9BC4` |
| Green | `#1B2E1F` | `#24382A` | `#2F4435` | `#35523D` | `#A9D9B8` | `#B5E0C4` | `#8AC49B` |
| Orange | `#2E251B` | `#382E24` | `#443B2F` | `#524535` | `#D9C4A9` | `#E0D1B5` | `#C4B08A` |
| Teal | `#1B2E2E` | `#243838` | `#2F4444` | `#355252` | `#A9D9D9` | `#B5E0E0` | `#8AC4C4` |

The theme effect also updates `meta[name="theme-color"]` to the theme's dark color.

## Reminders on the web

`src/web/services/reminderService.ts` exposes capability detection and permission requests:

- No Notification API support: returns `unsupported`.
- Permission denied: returns `denied`.
- Otherwise `available`, and `requestReminderPermission()` calls `Notification.requestPermission()`.
- `describeReminderLimits()` explains that browsers do not provide iOS-style durable local scheduling for every PWA and that Tally stores the plan and can show notifications while active.
- `reminderText()` formats single daily times or periodic interval ranges for detail views.
- `smartReminderBody()` builds reminder copy shared with iOS messaging: completed-today message, streak messages, consistency encouragement and default nudge.

The web app intentionally does not simulate background notifications. Reminder configuration is preserved in the habit model and exported/imported with JSON.

## Export and import

`src/web/services/exportService.ts` handles data portability:

- `exportData()` returns `{ exportedAt, appVersion, habits }` where each habit embeds its entries. `appVersion` comes from `__APP_VERSION__`, injected from `package.json` by Vite define.
- `downloadExport()` creates a downloaded `tally-export-YYYY-MM-DD.json` file.
- `validateExportData()` strictly validates structure and bounds before any write:
  - root object with valid ISO `exportedAt` and string `appVersion`;
  - at most 1,000 habits and 50,000 entries per habit;
  - UUID-like or up to 128-character ids, names up to 200 characters, icons up to 100 characters;
  - hex colors, ISO dates, booleans and bounded integers;
  - `frequency` in `Daily | Weekly`, `reminderType` in `Single | Periodic`;
  - `targetPerWeek` 1 to 7 (defaults to 7 for daily), `dailyTarget` 1 to 24 (default 1);
  - `periodicIntervalHours` 1 to 24 (default 2), at most 64 reminder times;
  - optional `sortOrder` 0 to 1,000,000.
- `importData()` validates first, then merges inside one Dexie transaction. Existing habits and entries are matched by lowercased UUID, so uppercase iOS UUIDs update the same records as lowercase web UUIDs. Missing `sortOrder` appends the habit using the current habit count.
- `recentActivity()` returns the creation event plus up to six positive completions sorted newest first.

Invalid imports throw before touching existing data. See [Data model](data-model.md) for the full JSON shape.

## PWA configuration

`vite.config.ts` configures `VitePWA`:

- `registerType: "autoUpdate"` and `registerSW({ immediate: true })`.
- Manifest: name and short name `Tally`, `id: "/"`, `start_url: "/app"`, `scope: "/"`, standalone display, portrait orientation, theme `#2A2438`, background `#1F1B2E`, 192 and 512 icons, plus maskable 512 icon.
- Workbox `generateSW` precaches `**/*.{js,css,html,ico,png,svg,woff2}` with navigation fallback `/index.html`.
- Navigation requests use a `NetworkFirst` runtime cache named `tally-navigation` with a 3-second network timeout.
- `define` injects `__APP_VERSION__` from `package.json` for both Vite and Vitest builds.

The production build outputs to `dist/web/`. Serving that directory over HTTPS with SPA fallback to `index.html` is enough to host the landing page, app and offline shell.

# Web PWA

The web client in `src/web/` is a React 18 single-page application built with Vite and packaged as an installable Progressive Web App by `vite-plugin-pwa`.

## Stack and entry points

| Area | Files | Notes |
| --- | --- | --- |
| Entry | `src/web/main.tsx`, `index.html` | Mounts React inside `BrowserRouter`, registers the service worker with `registerSW({ immediate: true })` |
| Routing and shell | `src/web/app/App.tsx` | Landing page at `/`, app shell and bottom tabs under `/app`, legacy redirects |
| Landing page | `src/web/features/landing/LandingPage.tsx` | Editorial hero, interactive today demo, manifesto, bento features, install options and footer |
| Habits | `src/web/features/habits/` | `HomeView`, `HabitCard`, `HabitDetailView` |
| Statistics | `src/web/features/statistics/StatisticsView.tsx` | Summary cards, weekly chart, rankings and overall grid |
| Settings | `src/web/features/settings/SettingsView.tsx` | Theme, day boundary, notifications, data, sync account, feedback and reset |
| Components | `src/web/components/` | `ContributionGrid`, `HabitForm`, `StatCard`, `SymbolIcon` |
| Persistence | `src/web/db/database.ts`, `src/web/services/repository.ts` | Dexie schema and mutations |
| Domain logic | `src/web/services/habitLogic.ts`, `statistics.ts`, `exportService.ts`, `reminderService.ts` | Pure calculations, validation and platform capabilities |
| Sync auth client | `src/web/services/syncAuthService.ts` | Calls `/api/auth/*` and stores the current account |
| Sync client and hook | `src/web/services/syncService.ts`, `src/web/hooks/useSync.ts` | `POST /api/sync` replication, conflict guards, tombstones, account isolation and automatic/manual sync |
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

`TallyDatabase` (database name `tally-web`) uses Dexie schema versions 1 to 4. Version 4 defines:

| Table | Primary key | Indexes |
| --- | --- | --- |
| `habits` | `id` | `sortOrder`, `createdAt` |
| `entries` | `id` | `habitId`, `[habitId+date]`, `date` |
| `settings` | `id` | Single device-only record with id `"settings"` |
| `devices` | `id` | Single device profile with id `"device"` |
| `syncAccount` | `id` | Current account with id `"sync"` |
| `syncState` | `id` | Account association, revision cursor and reconciled record timestamps |
| `syncTombstones` | `key` | Pending local deletions (`entity`, `updatedAt`) |

Version 2 lived alongside an early `auth` table; version 3 replaced it with `devices` and `syncAccount`; version 4 added `syncState` and `syncTombstones` for optional account sync. Version 4 leaves existing local data intact.

### Repository operations

`src/web/services/repository.ts` exposes the mutation surface:

- `createHabit(values)` assigns a random UUID, `createdAt`, `updatedAt`, reminder configuration and `sortOrder = max + 1`.
- `updateHabit(habit, values)` updates editable fields while preserving id, creation time, sort order and entries, and stamps `updatedAt`.
- `deleteHabit(id)` deletes entries and the habit in one read/write transaction and records habit + entry tombstones in `syncTombstones`.
- `toggleHabitDate(habit, date, daySwitchHour)` runs in a transaction, re-reads the current habit and entries, computes the toggle and creates or updates the entry with a fresh `updatedAt`. Overlapping clicks serialize instead of creating duplicate day entries.
- `reorderHabits(ids)` writes sequential `sortOrder` values in one transaction and stamps changed habits.
- `ensureInitialSortOrder()` normalizes legacy data where every habit shares the same sort order by sorting on `createdAt`, stamping changed habits. If only one unique order exists and it is already sequential, it does nothing, avoiding live-query loops.
- `resetAllData()` records tombstones for all habits/entries and clears them. When sync is connected, these deletions propagate on the next sync (the confirmation modal explains this).

`importData()` stamps imported habits and entries with the current time and removes matching local tombstones so the next sync uploads them. Device settings imported from JSON still change only this browser.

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

`LandingPage` uses an original editorial design: display serif headlines, a restrained dark plum palette with lilac, mint and cyan accents, and system fonts with no extra dependencies. The page title and headline are **"Show up. Watch it add up."**

- **Header:** Tally icon and wordmark, section links (**Why Tally**, **Features**, **Get the app**), a **Docs** link to the published MkDocs site, a version pill (`vX.Y.Z`) linking to the matching GitHub release, GitHub icon and an **Open app** button to `/app`.
- **Hero:** eyebrow, headline, local-first description, **Start tracking** CTA to `/app`, **Install app** button and trust row (no account required, works offline, open source MIT). The right side renders `HabitDemo`: three toggleable habits (**Read 20 pages**, **Exercise**, **Hydrate**) with `aria-pressed`, a live `x/3 done` count, a seven-day contribution grid whose today column reflects the toggles, a status message and an `x/21 this week` total. State is local React state and resets on reload.
- **Manifesto:** "Most trackers count streaks. We help you notice the days you show up." with supporting copy and four facts: 0 accounts required, 100% on-device data, 2 clients on one model and 5 matte themes.
- **Bento features:** five cards with CSS and SVG visuals: contribution grids (15x7 deterministic sample), behavior strength curve, daily and weekly goals, themes and day-boundary example, and local-first data chips covering on-device storage, JSON export/import and optional account sync.
- **Get the app:** installable PWA tile (native install button or installed badge, PWA guide link, fallback hint), native iOS via SideStore tile (slash-wrapped AltSource-compatible source URL, **Copy** button, SideStore setup, AltStore, iloader, source JSON, IPA download and iOS guide links) and an optional LiveContainer card linking to LiveContainer setup and the iOS guide with the app-only/no-widget limitation. The Copy button uses `navigator.clipboard.writeText` with a hidden textarea and `document.execCommand("copy")` fallback, then shows **Copied** for two seconds. Desktop also shows `public/screenshots/ios-home.png` in a phone frame with a local-first badge.
- **Final CTA and footer:** **Open Tally** and **Read the docs** buttons, section/GitHub/docs links, the shared app version from `__APP_VERSION__`, copyright and an as-is/open-source note.
- **Install prompt:** `useInstallPrompt()` captures `beforeinstallprompt`, calls `prompt()`, tracks `appinstalled` and standalone display mode via `matchMedia("(display-mode: standalone)")`. When a native prompt is available, the hero **Install app** button opens it; otherwise it scrolls to `#get`. The PWA tile install button shows browser or iOS add-to-home-screen instructions when no native prompt is available.

`public/screenshots/ios-home.png` is the landing page's only image asset and is precached with the rest of the app shell. The page also honors `prefers-reduced-motion` by disabling hover transforms and transitions.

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
- **Sync:** create or connect a sync account (same-origin `/api`), choose **Sync Now** or let sync run automatically after connect and on online/focus/visibility events, see connected status, last synced time and results, and disconnect locally or remotely. An account mismatch pauses sync and requires explicit **Replace Local Data with Account Data** confirmation; session expiry keeps local data and asks for sign-in again. The section explains that habits and history sync while theme, day boundary, reminders and notification permission stay on the device.
- **Feedback:** mailto link and App Store link.
- **Reset All Data:** confirmation modal that clears IndexedDB (and explains that connected sync also deletes those records from the account on the next sync).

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

- `exportData()` returns `{ exportedAt, appVersion, settings, habits }` where each habit embeds its entries and `settings` contains `selectedTheme`, `daySwitchHour` and `notificationsEnabled`. `appVersion` comes from `__APP_VERSION__`, injected from `package.json` by Vite define.
- `downloadExport()` creates a downloaded `tally-export-YYYY-MM-DD.json` file.
- `validateExportData()` strictly validates structure and bounds before any write:
  - root object with valid ISO `exportedAt` and string `appVersion`;
  - at most 1,000 habits and 50,000 entries per habit;
  - UUID-like or up to 128-character ids, names up to 200 characters, icons up to 100 characters;
  - hex colors, ISO dates, booleans and bounded integers;
  - `frequency` in `Daily | Weekly`, `reminderType` in `Single | Periodic`;
  - `targetPerWeek` 1 to 7 (defaults to 7 for daily), `dailyTarget` 1 to 24 (default 1);
  - `periodicIntervalHours` 1 to 24 (default 2), at most 64 reminder times;
  - optional `sortOrder` 0 to 1,000,000;
  - optional `settings` object with a known theme, `daySwitchHour` 0 to 6 and boolean `notificationsEnabled`; malformed settings reject the whole file.
- `importData()` validates first, then merges inside one Dexie transaction. Existing habits and entries are matched by lowercased UUID, so uppercase iOS UUIDs update the same records as lowercase web UUIDs. Missing `sortOrder` appends the habit using the current habit count. Optional `settings` replace stored preferences; legacy exports without settings keep the existing values. iOS-only `notificationHistory` is ignored on web.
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

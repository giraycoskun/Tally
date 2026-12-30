# Getting started

## Requirements

- **Node.js 24 or newer** for the PWA and sync server.
- **npm** for dependencies and scripts.
- **Python 3.12+ (optional)** for building this documentation site locally.
- **Xcode 16+**, **XcodeGen** and an iOS 17+ simulator or device for the native app.

```bash
git clone https://github.com/giraycoskun/Tally.git
cd Tally
npm install
```

## Web and sync server development

```bash
npm run dev        # Vite PWA on http://localhost:5173, sync API on http://localhost:3000
npm run typecheck  # TypeScript for web and server
npm run lint       # ESLint
npm test           # Vitest web and server suites
npm run build      # dist/web (PWA) and dist/server (Fastify bundle)
npm start          # run the bundled sync server from dist/server
```

Vite proxies `/api` to `http://127.0.0.1:3000` in development, so the PWA calls the sync server on the same origin.

### Routes

| URL | Screen |
| --- | --- |
| `/` | Public landing page with an interactive today demo, feature overview and PWA/iOS install guidance |
| `/app` | Habit home: Last 7 Days, Today quick-complete row, habit cards with compact grids, overall activity |
| `/app/habits/:id` | Habit detail: stats, behavior curve, reminder summary, activity grid, recent activity, edit/delete |
| `/app/stats` | Statistics dashboard |
| `/app/settings` | Theme, day boundary, notifications, export/import, sync account, feedback, reset |
| `/habits/:id`, `/stats`, `/settings` | Legacy redirects to the `/app` routes |
| Any unknown path | Redirects to `/app` |

The PWA manifest uses `start_url: "/app"` with `id: "/"` so installed apps launch directly into the app while preserving the install identity.

### Environment variables

Server configuration is validated with Zod in `src/server/config/env.ts`.

| Variable | Default | Purpose |
| --- | --- | --- |
| `NODE_ENV` | `development` | `development`, `test` or `production` |
| `HOST` | `127.0.0.1` | Listen address |
| `PORT` | `3000` | Listen port |
| `DATABASE_PATH` | `./data/tally.sqlite` | SQLite file path; parent directories are created automatically |
| `SESSION_DAYS` | `60` | Session lifetime in days, from 1 to 365 |
| `ALLOW_REGISTRATION` | `true` | Set `false` to reject new registrations while keeping login available |
| `TRUST_PROXY` | empty | Comma-separated proxy IPs or CIDRs whose `X-Forwarded-For` header is trusted |
| `LOG_LEVEL` | `info` | Fastify log level: `fatal`, `error`, `warn`, `info`, `debug`, `trace` or `silent` |

See `.env.example` for a template. Pass values through your shell or process manager, or use Node's `--env-file` support when starting the server. Leave `TRUST_PROXY` empty unless Tally runs behind a reverse proxy you control; otherwise clients can spoof their source IP for rate limiting.

### Database migrations

Migrations in `src/server/migrations/` run automatically when `src/server/index.ts` starts. Run them without starting the server:

```bash
npm run server:migrate
```

`runMigrations` reads migrations from `resolve(process.cwd(), "src/server/migrations")`, so start the server from the repository root or include `src/server/migrations` next to the bundle in your deployment.

## Optional account sync setup and restore

Local use, offline tracking and JSON export/import work without an account. To sync between clients:

1. Start the self-hosted server (`npm run dev:server`, or `node dist/server/index.js`) with a SQLite `DATABASE_PATH` you control. For production, serve the PWA and `/api` on one HTTPS origin and enter that HTTPS URL in the iOS app.
2. On the first client, open **Settings → Sync → Create Sync Account** (PWA or iOS). On iOS enter the server URL first (locally `http://127.0.0.1:3000` works on the simulator). Save the one-time sync code shown after creation; it cannot be viewed again.
3. On another client, open **Settings → Sync → Connect Existing Account** (PWA) or **Sign In to Sync Account** (iOS) and enter the username and sync code. First sync merges any existing local data with the account's server data instead of clearing either side.
4. **Restore after deleting and reinstalling iOS:** reinstall the app, open Settings → Sync → **Sign In to Sync Account**, enter the server URL, username and sync code. The first sync pulls all synced habits and completion history. Theme, day boundary, reminder preferences/permissions, notification history and widget placement are device-local and start from that device's defaults; reminders can be enabled on the new device as needed. JSON export/import remains available as a separate backup.
5. **Offline and conflicts:** edits made offline remain local and upload on the next successful sync. The server resolves concurrent edits per habit/entry by the later `updatedAt` (device id breaks exact timestamp ties) and propagates deletions as tombstones. If local data belongs to a different sync account, sync pauses until you explicitly choose **Replace Local Data with Account Data**. Disconnecting revokes the session when reachable and keeps local habits on the device.

See [Sync server](sync-server.md) for the full wire protocol, merge rules and data boundary table.

## Native iOS development

```bash
cd ios
brew install xcodegen
xcodegen generate
open Tally.xcodeproj
```

Build and test from the repository root:

```bash
xcodebuild test -project ios/Tally.xcodeproj -scheme Tally \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:TallyTests
```

Remove `-only-testing:TallyTests` to also run the XCUITest UI suite. Regenerate the committed Xcode project after changing `ios/project.yml` or adding Swift files.

## Install the PWA

1. Deploy or run the PWA over HTTPS (localhost is treated as secure by browsers during development).
2. Open the root URL and choose **Open Tally** to use the app at `/app`.
3. Install it:
   - **iPhone / iPad (Safari):** Share then **Add to Home Screen**.
   - **Android / desktop (Chrome or Edge):** browser menu then **Install app** or **Add to Home screen**.
4. Launch Tally from the home screen. Data is stored in IndexedDB in that browser profile.

The landing page's hero **Install app** button calls the browser `beforeinstallprompt` prompt when available and otherwise scrolls to the **Get the app** section. The PWA tile there shows browser-specific installation steps when no native prompt is available.

## Native iOS installation

Tally is distributed as a sideload IPA for [SideStore](https://docs.sidestore.io/docs/installation/prerequisites), [AltStore](https://altstore.io/) or [iloader](https://iloader.app/). SideStore is recommended: install it with its official guide (iloader on a computer once, LocalDevVPN, Developer Mode and trusting the developer app; AltStore and AltServer are not required), then add the source

`https://raw.githubusercontent.com/giraycoskun/Tally/main/ios/altstore.json`

or download `Tally.ipa` from the latest `ios-v*` GitHub release and sign it with your own Apple Account in SideStore. AltStore uses AltServer, while iloader can load `Tally.ipa` directly. SideStore is compatible with this AltSource JSON; the `altstore.json` filename is kept for compatibility. The IPA carries an ad-hoc signature with the App Group so the sideloader can provision the **Tally Widgets** extension; keep **Tally Widgets** enabled when signing. Removing the extension or denying its App Group leaves the app usable but disables the **Tally Today** widget. Free accounts are limited to three active apps and app extensions combined (including the sideloader), have a 10 App ID weekly limit, and must refresh every seven days. After installing, add **Tally Today** from the Home Screen widget gallery. See [Native iOS](native-ios.md) and `ios/README.md` for details.

The optional [LiveContainer](https://livecontainer.github.io/docs/installation) path runs Tally as a guest app inside one signed app. LiveContainer does not support guest app extensions or apply guest App Group entitlements, so **Tally Today is unavailable** and a direct SideStore, AltStore or iloader installation is required for the widget. That path is app-only and has not been verified on a physical device with Tally.

## Documentation locally

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements-docs.txt
.venv/bin/mkdocs serve
```

Open `http://127.0.0.1:8000`. To validate the same strict build used by CI and GitHub Pages:

```bash
.venv/bin/mkdocs build --strict
```

The build output goes to `site/`, which is ignored by Git. See [Deployment and releases](deployment.md) for how the Docs workflow publishes the site.

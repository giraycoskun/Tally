# Sync server

The server in `src/server/` is a Fastify 5 API backed by SQLite through Kysely. It provides optional account authentication and account-scoped habit data sync for the web PWA and native iOS app. Local-only use never requires the server, and manual JSON export/import remains available independently of sync.

## Component layout

| File | Responsibility |
| --- | --- |
| `src/server/index.ts` | Loads environment, opens SQLite, runs migrations, builds Fastify, listens and handles `SIGINT`/`SIGTERM` |
| `src/server/app.ts` | `buildServer` factory, `/api/health`, auth and sync route registration, trust-proxy option |
| `src/server/config/env.ts` | Zod schema for environment variables |
| `src/server/auth/credentials.ts` | Username normalization, sync code generation/normalization/validation, Argon2id hashing, session token generation and SHA-256 hashing |
| `src/server/auth/schemas.ts` | Zod request body schemas for register and login |
| `src/server/auth/service.ts` | Registration, login, token authentication, session revocation and rate-limit queries |
| `src/server/auth/routes.ts` | HTTP routes, bearer token parsing, registration attempt limiter, auth error mapping |
| `src/server/sync/schemas.ts` | Zod schemas for sync requests, habit/entry data and tombstones; ID and ISO date normalization |
| `src/server/sync/service.ts` | Transactional pull/push merge, revision cursor management, last-writer-wins conflict handling and tombstones |
| `src/server/sync/routes.ts` | Authenticated `POST /api/sync` route with an 8 MiB body limit |
| `src/server/db/sqlite.ts` | Opens better-sqlite3 with WAL, foreign keys and busy timeout; wraps Kysely |
| `src/server/db/migrations.ts` | Applies sorted `.sql` files from `src/server/migrations/` inside transactions and records them in `schema_migrations` |
| `src/server/db/schema.ts` | TypeScript table interfaces for Kysely |
| `src/server/migrations/*.sql` | SQL schema and metadata migrations |

## Configuration

Environment is parsed by `loadEnv()` from `process.env`:

| Variable | Default | Validation |
| --- | --- | --- |
| `NODE_ENV` | `development` | `development`, `test`, `production` |
| `HOST` | `127.0.0.1` | Non-empty string |
| `PORT` | `3000` | Integer 1 to 65535 |
| `DATABASE_PATH` | `./data/tally.sqlite` | Non-empty string; parent directory created automatically |
| `SESSION_DAYS` | `60` | Integer 1 to 365 |
| `ALLOW_REGISTRATION` | `true` | `true` or `false` string, converted to boolean |
| `TRUST_PROXY` | empty | Comma-separated proxy IPs/CIDRs; empty disables trust proxy |
| `LOG_LEVEL` | `info` | Fastify log level |

When `TRUST_PROXY` is non-empty, `index.ts` splits it on commas, trims entries and passes the list as Fastify's `trustProxy` setting. With an empty value, `request.ip` ignores `X-Forwarded-For`, preventing source-IP spoofing for login and registration rate limiting.

## SQLite schema

Migrations run automatically at startup and pre-create `schema_migrations`. `0001_foundation.sql` creates app metadata, `0002_auth.sql` creates users, devices, sessions and login attempts, and `0003_sync.sql` creates sync state and records.

### Auth tables

- `app_metadata`: `key` primary key, `value`, `updated_at`; seed row `schema = foundation` drives `/api/health`.
- `users`: `id` primary key, `username`, unique `normalized_username`, `sync_code_hash` (Argon2id, never the raw code), timestamps.
- `devices`: `id`, `user_id` cascade FK, client `device_id`, nullable `name`, timestamps, unique `(user_id, device_id)`.
- `sessions`: `id`, `user_id` cascade FK, unique `token_hash` (SHA-256 hex), `device_id`, `device_name`, `created_at`, `last_used_at`, `expires_at`, nullable `revoked_at`.
- `login_attempts`: `id`, `normalized_username`, `ip_address`, `succeeded` (`0` or `1`), `created_at`, with username/created and IP/created indexes.

### Sync tables

- `sync_state`: `user_id` primary key (cascade FK to `users`), `revision` integer. Stores the next revision counter per account. A revision is incremented once for a request that applies at least one change and is shared by every record changed in that request.
- `sync_habits`: composite primary key `(user_id, id)`, `updated_at` (client mutation timestamp normalized to ISO milliseconds), `updated_by` (device UUID used as deterministic tie-breaker), `deleted` (`0` or `1` tombstone), nullable `data` JSON, and `revision`. Indexed on `(user_id, revision)`.
- `sync_entries`: same shape as `sync_habits` for habit entries.

Every query and write is scoped by the authenticated `user_id`; identical record IDs in different accounts are independent rows.

## Authentication flows

The auth API registers users, issues one-time sync codes, logs in and manages sessions as documented in the [API reference](api.md):

1. `POST /api/auth/register` validates the username and UUID device id, enforces registration rate limits, hashes a generated Crockford sync code with Argon2id, stores only the hash, upserts the device and returns a session plus the one-time sync code.
2. `POST /api/auth/login` checks failed-attempt limits over a 15-minute window, verifies the Argon2id sync code hash, records the attempt, upserts the device and creates a new session.
3. `POST /api/auth/logout`, `GET /api/auth/sessions` and `DELETE /api/auth/sessions/:id` require a bearer token whose SHA-256 hash matches an active, unrevoked, unexpired session; authentication updates `last_used_at`.
4. Failed attempts from one source IP do not lock out another source IP. `TRUST_PROXY` controls whether forwarded source addresses are trusted.
5. Error codes map to stable API errors: `409 username_unavailable`, `401 authentication_failed`, `429 rate_limited`, `403 registration_disabled` and `400 invalid_request`.

## Habit sync protocol

### Request

`POST /api/sync` requires `Authorization: Bearer <session token>` and a JSON body:

```json
{
  "since": 2,
  "deviceId": "11111111-1111-4111-8111-111111111111",
  "changes": {
    "habits": [
      {
        "id": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
        "updatedAt": "2026-12-30T10:00:00.000Z",
        "deleted": false,
        "data": {
          "id": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
          "name": "Read",
          "icon": "book.fill",
          "colorHex": "#4CAF50",
          "createdAt": "2026-02-01T00:00:00.000Z",
          "frequency": "Daily",
          "targetPerWeek": 7,
          "dailyTarget": 1,
          "sortOrder": 0,
          "reminderEnabled": false,
          "reminderType": "Single",
          "reminderTime": null,
          "reminderTimes": [],
          "periodicStartTime": null,
          "periodicEndTime": null,
          "periodicIntervalHours": 2
        }
      }
    ],
    "entries": [
      {
        "id": "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
        "updatedAt": "2026-12-30T10:01:00.000Z",
        "deleted": false,
        "data": {
          "id": "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
          "habitId": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
          "date": "2026-12-30T00:00:00.000Z",
          "completed": true,
          "count": 1
        }
      }
    ]
  }
}
```

- `since` is the last server revision the client applied (`0` for a first sync).
- Records with `deleted: true` are tombstones; their `data` may be `null` or omitted.
- `updatedAt` is normalized to ISO-8601 UTC with milliseconds. UUID-shaped IDs are normalized lowercase so web and iOS reference the same record.
- Habit data uses the same fields and bounds as JSON export validation: 1–200 character name, hex color, `Daily`/`Weekly`, weekly target 1–7, daily target 1–24, sort order 0–1,000,000, reminder type `Single`/`Periodic`, up to 64 reminder times, periodic interval 1–24 hours. Optional reminder date fields may be omitted or null and are normalized to null.
- Entry data validates `habitId`, ISO date, `completed` and `count` 0–1,000.
- Limits: at most 1,000 habit records, 50,000 entry records and an 8 MiB request body.
- A non-deleted record must include `data` whose `id` matches the record `id`.

### Response

```json
{
  "revision": 3,
  "serverTime": "2026-12-30T10:02:00.000Z",
  "applied": 2,
  "conflicts": 0,
  "changes": {
    "habits": [
      {
        "id": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
        "updatedAt": "2026-12-30T10:00:00.000Z",
        "deleted": false,
        "data": { "...": "stored habit data" }
      }
    ],
    "entries": []
  }
}
```

- `revision` is the account's current revision after the request. The client stores it as its next `since` cursor.
- `changes` contains every record in the account with `revision > since` (or all records when `since` is ahead of the server, forcing a full resync), plus the final server version of every record touched by the request so stale or losing pushes converge.
- `applied` counts incoming records accepted or changed in this request; `conflicts` counts incoming records rejected because the server already has a newer version with different content.
- Deleted records are returned with `deleted: true` and `data: null`.

### Merge and conflict rules

All work for one request runs in a single SQLite transaction. For each incoming record, compared with the stored record keyed by `(user_id, id)`:

1. **Identical retransmission:** same `deleted` state and canonical data. Nothing is written and no revision is bumped.
2. **Last writer wins:** compare `updatedAt`; the later timestamp wins. If timestamps are equal, the lexicographically larger device UUID (`updated_by`) wins deterministically. A retransmission from the same device at the same timestamp with changed content is accepted.
3. **Losers are reported:** an older or tie-losing incoming record is not written, increments `conflicts`, and the response includes the winning server record so the client updates its local copy.
4. **Tombstones are regular records:** a deletion wins over older edits and propagates to every client. A newer edit (for example recreating the habit or restoring a backup) resurrects the record by beating the tombstone timestamp.
5. **No cross-account access:** every read, write, cursor and revision is scoped to the authenticated user's `user_id`.

Records are merged per habit and per entry. Entries are independent per day, so concurrent completion changes on different days do not conflict; edits to the same entry or habit metadata resolve by the rule above.

## Client replication behavior

Both the web PWA (`src/web/services/syncService.ts`) and iOS (`ios/Tally/Core/SyncService.swift`) use the same model:

- **Local record timestamps:** every syncable mutation stamps `updatedAt` on the habit or entry: create/edit/reorder/import for habits, and completion toggles/import/notification actions/widget replay for entries. Legacy records without `updatedAt` fall back to `createdAt` for habits or `date` for entries. iOS truncates timestamps to milliseconds before comparing or sending to match the server's ISO precision.
- **Deletions:** deleting a habit records a local tombstone for the habit and its entries; Reset All Data records tombstones for all current records. Explicit deletion rows are stored in IndexedDB `syncTombstones` or the iOS `sync-state.json` file.
- **Sync state:** each client stores the account `userId` the local data belongs to, the last server `cursor`, the `updatedAt` snapshot of records last reconciled with the server, and pending tombstones. The web stores this in `syncState`; iOS stores it in Application Support `Tally/sync-state.json`. A safety net also synthesizes tombstones for snapshot records missing locally.
- **Delta push:** only records whose `updatedAt` differs from the last reconciled snapshot are sent, plus all pending tombstones.
- **Pull and apply:** server changes are applied in one local transaction/file update after the network response. If a local record was edited again while the request was in flight and its `updatedAt` is newer than the server record, the local copy is kept and its snapshot stays stale so the next sync pushes it. Server tombstones delete local records and cascade local habit entries; live records winning over local tombstones remove the tombstone and restore the record. Entries whose habit is absent locally are ignored.
- **First connection with data on both sides:** the first sync sends all local records and tombstones with `since: 0`; the server merges them with existing account data and returns the combined result. Neither side is cleared.
- **Offline edits:** local mutations work without the server. A failed sync keeps all local data, timestamps and tombstones; the next successful sync uploads them. The PWA also retries automatically on `online`, focus and visibility changes.
- **Account isolation:** if local sync state belongs to a different `userId` than the signed-in account, sync stops with an explicit account-mismatch state before sending any data. The user must confirm replacing local data with the signed-in account's data; the server account and other account's data are untouched until then. Disconnecting keeps local data and the account association so signing into another account cannot silently upload it.
- **Session expiry:** a `401` keeps local data and prompts the user to sign in again. The same account resumes from the stored cursor and snapshot after authentication.
- **Reset while connected:** Reset All Data records tombstones so the deletion propagates on the next sync; the confirmation text explains this when an account is connected.
- **Manual export/import:** JSON export/import remains available with or without sync. Import stamps imported records with the current time and clears matching local tombstones so imported data is pushed on the next sync; settings remain device-local.

### Synced vs device-only data

| Data | Synced to account? | Notes |
| --- | --- | --- |
| Habits (name, icon, color, frequency, targets, sort order, reminder configuration) | Yes | Reminder configuration travels with the habit |
| Habit completion entries (`date`, `completed`, `count`) | Yes | Independent records with tombstones |
| Deletions | Yes | Tombstones in sync records |
| Theme, day boundary, reminder toggle | No | Web `settings` / iOS `UserDefaults`, per device |
| Notification permission, delivered notifications/inbox, widget placement | No | Device-managed OS/app state |
| Sync account, session token, device ID, sync cursor/snapshots | No | Local auth/sync state only; never in exports or another account |

## Setup and restore flow

1. **Run the backend** over HTTPS (or local HTTP for development): `npm run build`, then `node dist/server/index.js` with `DATABASE_PATH` pointing at the server's SQLite file and `src/server/migrations` available relative to the working directory. Put the PWA and `/api` on one origin behind a reverse proxy; set `TRUST_PROXY` only for that proxy.
2. **Connect a client:**
   - **PWA:** open Settings → Sync → **Create Sync Account** (returns a one-time sync code) or **Connect Existing Account** with username and sync code. The PWA calls the same-origin `/api` proxy.
   - **iOS:** open Settings → Sync → **Create Sync Account** or **Sign In to Sync Account**, entering the server base URL (for local testing `http://127.0.0.1:3000`; production should use HTTPS), username and sync code. iOS stores the session token and account metadata in the Keychain and records an install marker in `UserDefaults`; a reinstall has no marker, so it requires signing in again instead of reusing a stale Keychain session.
3. **Save the sync code** when creating an account. It is shown once and only its Argon2id hash is stored on the server.
4. **Restore after reinstall or on a new device:** install Tally, leave local data empty (or keep existing local data for a merge), open Settings → Sync, choose **Sign In to Sync Account**, enter the server URL, username and sync code. The first sync pulls all habits and entries from the account and restores completion history; device preferences, permissions and widget placement start fresh or stay as configured on that device.
5. **Disconnect:** revokes the session on the server when reachable and removes local account credentials while keeping local habit data. The session list in the PWA can also revoke other devices.

## Operational notes and limits

- The server is API-only: it does not serve the built PWA or docs and does not register CORS headers. In development Vite proxies `/api` to port 3000; in production put the PWA and `/api` behind one HTTPS origin with a reverse proxy.
- `runMigrations` resolves `src/server/migrations` relative to `process.cwd()`. Run the bundled server from the repo root or copy migrations alongside the deployment.
- Registration attempt counters are in memory per process. Login attempt history is persisted in SQLite.
- There is no password reset, account deletion or sync-code rotation endpoint yet; delete users directly in SQLite if needed.
- Sync records are not end-to-end encrypted; protect the server database and use HTTPS.
- SQLite WAL creates adjacent `-wal` and `-shm` files; back up the database safely or stop the server before copying.

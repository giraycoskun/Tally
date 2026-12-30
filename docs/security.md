# Security

Tally is a local-first personal habit tracker with an optional self-hosted authentication server. It is designed for individual or household use, not as a multi-tenant SaaS service. This page documents the trust boundaries, implemented controls and known limitations.

## Trust boundaries

```mermaid
flowchart TB
    subgraph Client["User device"]
        PWA["PWA origin<br/>IndexedDB · landing page"]
        SW["Service worker cache<br/>app shell"]
        IOS["iOS app<br/>SwiftData + Keychain"]
    end
    subgraph SelfHosted["Self-hosted server"]
        API["Fastify /api<br/>auth + /api/sync"]
        DB["SQLite<br/>users · devices · sessions · login_attempts · sync records"]
        API --> DB
    end
    PWA -->|"HTTPS /api (optional account sync)"| API
    PWA --> SW
    IOS -->|"optional HTTPS account sync"| API
    IOS -->|"JSON export / import"| PWA
```

- **Local-first with optional account sync.** Habits, entries and settings are stored locally in IndexedDB and SwiftData. If the user connects a sync account, habits, entries and deletion tombstones are sent to the self-hosted server for that account. Without connecting, the server receives no habit data.
- **The server stores credentials, sessions and synced records.** Users have an Argon2id-hashed sync code; devices, sessions stored as SHA-256 token hashes, login attempts, and account-scoped sync records with revision cursors are stored in SQLite.
- **iOS network surface is opt-in.** The native app makes no requests until a sync account is connected; after that it sends authenticated `POST /api/sync` requests on explicit Sync Now and app activation. JSON export/import remains available independent of the network.
- **Account isolation is enforced server-side and client-side.** Every sync query/update is scoped by authenticated `user_id`. Clients stop before sending data if local sync state belongs to another account and require explicit local replacement confirmation.
- **The PWA and sync API are expected on one HTTPS origin.** The Fastify server registers no CORS headers and does not serve static files. Vite proxies `/api` in development; production should proxy the PWA and `/api` under the same HTTPS origin. iOS should use an HTTPS server URL outside local development.

## Authentication controls

### Sync codes

- Generated from 16 random bytes (128 bits) encoded with Crockford base32.
- Format is fixed to `TALLY-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XX`; normalization uppercases, trims, handles an optional prefix and maps ambiguous characters.
- Stored only as Argon2id hashes via `@node-rs/argon2` with memory cost 19,456 KiB, time cost 2 and parallelism 1.
- Returned once in the registration response. The server must never be configured to log request bodies containing the raw code.

### Session tokens

- Generated from 32 random bytes (256 bits) in Crockford base32.
- Stored as SHA-256 hex digests (`sessions.token_hash`), not plaintext.
- Sent by the PWA as an `Authorization: Bearer <token>` header.
- Validated on each protected request: the session must exist, not be revoked and not be expired; `last_used_at` is updated on success.
- `SESSION_DAYS` limits lifetime (default 60 days, maximum 365).

### Login and registration rate limits

- Registration is limited per source IP to 10 attempts per hour and globally to 2 concurrent hashes by default. The limiter runs before Argon2id hashing to reduce CPU abuse.
- Login failures are persisted in `login_attempts` and checked over a 15-minute window:
  - 8 failures for one account from one source IP;
  - 20 failures from one source IP across accounts.
- Failed attempts from one source do not block another source IP.
- `X-Forwarded-For` is honored only when `TRUST_PROXY` explicitly lists trusted proxy IPs/CIDRs. Leaving it empty prevents clients from spoofing their source address to evade limits.
- Registration can be closed after creating accounts with `ALLOW_REGISTRATION=false` while login remains available.

### Input validation

- Request bodies are validated with Zod schemas: username normalization and regex, UUID `deviceId`, bounded `deviceName`, and normalized/validated sync codes.
- Usernames are duplicate-checked and a SQLite unique constraint race is mapped to `409 username_unavailable`.
- Unknown users and wrong sync codes return the same `401 authentication_failed` error.
- Session revocation scopes updates by `user_id`, so users cannot revoke sessions belonging to other accounts.
- Sync bodies are validated with Zod before authentication/merge: bounded habit/entry record arrays, habit/entry field bounds, ID normalization, ISO date normalization, required data for active records, 8 MiB body limit, and rejection of invalid payloads with `400 invalid_request`.
- Sync merges use client `updatedAt` last-writer-wins with deterministic device-id tie-breaker, deletion tombstones and per-account revision scoping. Identical retransmissions are no-ops; stale writes cannot overwrite newer records; tombstones cannot resurrect from older edits.

## PWA and local data controls

- **Import validation:** `validateExportData` runs before writing anything and enforces object shapes, ISO dates, hex colors, bounded strings, bounded collections (1,000 habits, 50,000 entries per habit, 64 reminder times) and integer ranges, including optional `settings` (known theme, day boundary 0–6, boolean reminders toggle). Invalid imports leave existing data untouched. iOS additionally validates restored notification history (up to 100 records with bounded strings, valid UUIDs and dates).
- **Identifier canonicalization:** UUIDs are normalized to lowercase during web import, preventing duplicate records from case differences between iOS and web exports.
- **Service worker:** precaches the app shell and uses a navigation fallback; navigation requests use `NetworkFirst` with a 3-second timeout. Only static app assets are cached by the configured Workbox patterns.
- **No third-party runtime scripts on the PWA:** fonts are system fonts (`font: false` on docs, system font stack in the app), and the app loads its own bundled assets. Review any new script or remote asset before adding it.
- **Token storage caveat:** the web sync account token is stored in IndexedDB (`syncAccount`) because the PWA uses a bearer token rather than an HttpOnly cookie. Any script running on the PWA origin can read it, so keep the origin free of untrusted third-party scripts and serve the PWA from a trusted HTTPS deployment. This is a deliberate tradeoff of the current bearer-token auth design. Sync state/tombstones are in `syncState`/`syncTombstones`; account mismatch pauses sync before uploading local data to another account.
- **Sync data handling:** sync payloads contain habit names, reminder configuration and completion history in readable JSON; protect server database backups and use HTTPS. Device preferences, notification permission/inbox and widget state are not sent to the server.

## iOS data controls

- Habit and entry data stays in the app's SwiftData store on device unless the user connects a sync account.
- The sync account metadata and session token are stored in the iOS Keychain (`dev.giraycoskun.Tally.sync`) with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`; a `UserDefaults` install marker prevents a stale Keychain item from silently reconnecting after a fresh reinstall. Sync snapshot/cursor/tombstones live in Application Support `Tally/sync-state.json`.
- Local sync state is bound to the server `userId`; a different signed-in account cannot upload or mix local data without explicit **Replace Local Data with Account Data** confirmation. Disconnecting keeps local data and the account association.
- JSON exports are written to the temporary directory with the `tally-export-` prefix and removed after sharing or reset; cleanup only deletes files matching that prefix and `.json` extension.
- Import validation rejects malformed fields, out-of-range values and oversized collections before applying changes; imports stamp records and clear matching tombstones so they can sync without resurrecting old deletions.
- Notifications are local (`UNUserNotificationCenter`), not push notifications; there is no APNs entitlement or server dependency.
- Notification history is stored locally in `UserDefaults` under `notificationHistory_v1`. Records hold the notification title and body, habit UUID, delivery time and read time for up to 100 recent deliveries; Reset All Data clears them along with delivered notifications. JSON exports include preferences and inbox history, so treat export files as private local backups; sync account tokens and device profiles are never exported.
- The app is unsigned in release artifacts and self-signed by the user through SideStore, AltStore or iloader. Apple's seven-day free provisioning expiry applies. LiveContainer guest apps do not receive Tally's guest entitlements and cannot use the widget extension.

## Secrets and operational hygiene

- Never commit `.env`, SQLite database files, WAL files or sync codes. `.gitignore` excludes `.env`, `.env.*` except `.env.example`, `data/`, and SQLite files.
- Serve the PWA and sync API over HTTPS with HSTS at the reverse proxy. Do not expose the Fastify server directly to the public internet on plain HTTP.
- Configure `TRUST_PROXY` only for proxies you control. If the PWA, reverse proxy and API run on one host, trust only the local proxy address.
- Restrict who can reach the sync server; signup is open when `ALLOW_REGISTRATION=true` and only protects accounts with a guessable username by rate limit.
- Back up the SQLite database, including WAL state. Stop the server or use SQLite's backup tooling rather than copying files mid-write.
- Rotate sync codes or delete accounts directly in SQLite if a code or database is exposed; there is no admin console or password reset endpoint yet.
- Review dependency updates with `npm audit --omit=dev` and keep the Node.js runtime patched.

## Deployment checklist

1. Build the PWA with `npm run build` and serve `dist/web/` over HTTPS with SPA fallback to `index.html`.
2. Run the Fastify server with `NODE_ENV=production`, a strong filesystem location for `DATABASE_PATH`, and `ALLOW_REGISTRATION=false` once accounts exist.
3. Put both under one HTTPS origin (`/` for the PWA and `/api` proxied to Fastify) so the bearer-token auth calls are same-origin.
4. Set `TRUST_PROXY` to the reverse proxy address and make sure the proxy overwrites client-supplied forwarded headers appropriately.
5. Keep `npm run build` artifacts and `src/server/migrations` available to the server process.
6. Document account recovery: connect both clients to the same account to sync habits/history, keep JSON export/import as an offline backup path, and distribute sync codes only over trusted channels (they are shown once at registration).

## Known limitations

- The project has not had an independent security audit.
- Habit data is not end-to-end encrypted; IndexedDB, SwiftData and the server SQLite sync records rely on device/browser profile and server security, and synced data is readable by the server operator over HTTPS.
- The sync server is in-memory rate limited for registration attempts and has no admin UI, account deletion or sync code rotation endpoint.
- Client timestamps drive last-writer-wins conflict resolution; device clock skew can affect which concurrent edit wins. Equal timestamps use a deterministic device-id tie-break, and losing writes are reported with the winning server record rather than silently discarded.
- Sync clients keep tombstones indefinitely on the server; there is no automatic tombstone pruning endpoint yet.
- The web PWA cannot provide durable local reminders; this is a platform limitation rather than a security boundary.
- GitHub Pages publishes documentation only; the PWA and sync server are not automatically hosted by the Pages workflow.

Report security issues privately to the repository owner rather than opening a public issue with exploit details.

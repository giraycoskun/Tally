# Sync server

The server in `src/server/` is a Fastify 5 API backed by SQLite through Kysely. It is the authentication foundation for sync accounts: it registers users, issues one-time sync codes, authenticates logins, manages sessions and records login attempts. Habit data sync endpoints are intentionally out of scope for this release.

## Component layout

| File | Responsibility |
| --- | --- |
| `src/server/index.ts` | Loads environment, opens SQLite, runs migrations, builds Fastify, listens and handles `SIGINT`/`SIGTERM` |
| `src/server/app.ts` | `buildServer` factory, `/api/health`, auth route registration, trust-proxy option |
| `src/server/config/env.ts` | Zod schema for environment variables |
| `src/server/auth/credentials.ts` | Username normalization, sync code generation/normalization/validation, Argon2id hashing, session token generation and SHA-256 hashing |
| `src/server/auth/schemas.ts` | Zod request body schemas for register and login |
| `src/server/auth/service.ts` | Registration, login, token authentication, session revocation and rate-limit queries |
| `src/server/auth/routes.ts` | HTTP routes, bearer token parsing, registration attempt limiter, auth error mapping |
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

Migrations run automatically at startup and pre-create `schema_migrations`. `0001_foundation.sql` creates app metadata; `0002_auth.sql` creates users, devices, sessions and login attempts.

### `app_metadata`

- `key` primary key, `value`, `updated_at`
- Seed row `schema = foundation`; `/api/health` reports `database: "ok"` when it sees `foundation`

### `users`

- `id` text primary key (UUID)
- `username` text (normalized value stored as display username on registration)
- `normalized_username` text unique (lowercase, constrained by regex)
- `sync_code_hash` text (Argon2id encoded hash, never the raw code)
- `created_at`, `updated_at`

### `devices`

- `id` text primary key
- `user_id` foreign key to `users(id)` on delete cascade
- `device_id` text (client-generated UUID)
- `name` nullable display name
- `created_at`, `last_seen_at`
- Unique constraint on `(user_id, device_id)`; registration and login upsert `name` and `last_seen_at`

### `sessions`

- `id` text primary key
- `user_id` foreign key to `users(id)` on delete cascade
- `token_hash` text unique (SHA-256 hex of session token)
- `device_id`, `device_name` nullable
- `created_at`, `last_used_at`, `expires_at`, `revoked_at` nullable
- Indexes on `user_id` and `token_hash`

### `login_attempts`

- `id` text primary key
- `normalized_username`, `ip_address`
- `succeeded` integer (`0` or `1`)
- `created_at`
- Indexes on `(normalized_username, created_at)` and `(ip_address, created_at)`

SQLite runs with `journal_mode = WAL`, `foreign_keys = ON` and `busy_timeout = 5000`.

## Credentials and tokens

### Usernames

- Trimmed and lowercased by `normalizeUsername`.
- Must match `^[a-z0-9][a-z0-9_]{2,31}$` after normalization: 3 to 32 lowercase letters, numbers or underscores, starting with a letter or number.
- Duplicate usernames are detected before insert and also mapped from SQLite unique constraint races to a `409` `username_unavailable` response.

### Sync codes

- Generated from 16 random bytes encoded in Crockford base32 and formatted as `TALLY-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XX`.
- `normalizeSyncCode` trims, uppercases, removes an optional `TALLY-` prefix before re-adding it, and maps ambiguous Crockford characters `I`/`L` to `1` and `O` to `0`.
- Validation uses the fixed pattern with Crockford alphabet `0123456789ABCDEFGHJKMNPQRSTVWXYZ`.
- Hashing uses Argon2id via `@node-rs/argon2` with `memoryCost: 19456` KiB, `timeCost: 2` and `parallelism: 1`.
- The raw sync code is returned only in the registration response. Only the encoded hash is stored.

### Session tokens

- Generated from 32 random bytes encoded in Crockford base32.
- Returned once in the auth response and sent by clients as `Authorization: Bearer <token>`.
- Stored only as a SHA-256 hex digest (`token_hash`).
- Sessions expire after `SESSION_DAYS` days; `authenticateToken` rejects missing, revoked or expired sessions and updates `last_used_at` on success.

## Authentication flows

```mermaid
sequenceDiagram
    participant Client
    participant Routes as /api/auth
    participant Service
    participant DB as SQLite
    Client->>Routes: POST /register {username, deviceId, deviceName?}
    Routes->>Routes: allow registration? validate? registration limit?
    Routes->>Service: registerUser
    Service->>DB: check username, insert user with Argon2id hash, upsert device, insert session
    Service-->>Client: 201 {user, session, syncCode}
    Client->>Routes: POST /login {username, syncCode, deviceId, deviceName?}
    Routes->>Service: loginUser
    Service->>DB: check failures, verify Argon2id hash, record attempt, upsert device, insert session
    Service-->>Client: 200 {user, session}
    Client->>Routes: GET /sessions with Bearer token
    Routes->>Service: authenticateToken
    Service->>DB: lookup SHA-256 token hash, verify active and unexpired, update last_used_at
    Routes-->>Client: 200 {sessions, currentSessionId}
    Client->>Routes: POST /logout or DELETE /sessions/:id with Bearer token
    Routes->>Service: revokeSession for authenticated user
    Routes-->>Client: 200 {ok: true}
```

### Registration

- Rejected with `403 registration_disabled` when `ALLOW_REGISTRATION=false`.
- Body is validated by `registerBodySchema`: username rules, `deviceId` must be a UUID, optional `deviceName` 1 to 80 characters after trimming.
- Rate limiting before hashing:
  - In-memory per-source window: default 10 attempts per hour (`maxPerWindow: 10`, `windowMs: 3600000`).
  - Global concurrent registration cap: default 2 (`maxConcurrent: 2`).
  - Exceeding either returns `429 rate_limited`.
- On success returns the user, a new session and the one-time sync code with status `201`.

### Login

- Body is validated by `loginBodySchema`: username, normalized/validated sync code, UUID `deviceId`, optional `deviceName`.
- Failure limits are stored in `login_attempts` and checked per 15-minute window:
  - 8 failed attempts for the same account from the same source IP.
  - 20 failed attempts from the same source IP across accounts.
- Exceeding a limit returns `429 rate_limited`.
- Invalid username or sync code records a failed attempt and returns `401 authentication_failed`.
- Successful login records a successful attempt, upserts the device and creates a new session.

### Session operations

- `GET /api/auth/sessions` returns all sessions for the authenticated user ordered by `last_used_at` descending, including revoked sessions, plus `currentSessionId`.
- `DELETE /api/auth/sessions/:id` revokes the session only if it belongs to the authenticated user.
- `POST /api/auth/logout` requires a bearer token and revokes the current session.
- Revocation sets `revoked_at`; records remain for session history.

## Error mapping

`AuthError` codes map to stable API error strings in `routes.ts`:

| Code | HTTP status | API error |
| --- | --- | --- |
| `duplicate_username` | 409 | `username_unavailable` |
| `invalid_credentials` | 401 | `authentication_failed` |
| `unauthorized` | 401 | `authentication_failed` |
| `rate_limited` | 429 | `rate_limited` |
| validation failure | 400 | `invalid_request` |
| `allowRegistration === false` | 403 | `registration_disabled` |

Full request and response examples are in the [API reference](api.md).

## Operational notes and limits

- The server is API-only: it does not serve the built PWA or docs and does not register CORS headers. In development Vite proxies `/api` to port 3000; in production put the PWA and `/api` behind one HTTPS origin with a reverse proxy.
- `runMigrations` resolves `src/server/migrations` relative to `process.cwd()`. Run the bundled server from the repo root or copy migrations alongside the deployment.
- Registration attempt counters are in memory per process. Login attempt history is persisted in SQLite.
- There are no password reset, account deletion or habit sync endpoints yet.
- SQLite WAL creates adjacent `-wal` and `-shm` files; back up the database safely or stop the server before copying.

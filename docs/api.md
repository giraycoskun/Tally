# API reference

Base URL: same origin as the PWA in production (`/api`), or `http://127.0.0.1:3000` in local development. All request and response bodies are JSON.

Authenticated endpoints require:

```http
Authorization: Bearer <session token>
```

Error responses use a single `error` string:

```json
{ "error": "authentication_failed" }
```

## Health

### `GET /api/health`

No authentication. Verifies that the database is reachable and the metadata migration row reports `foundation`.

**Response `200`**

```json
{
  "ok": true,
  "database": "ok"
}
```

`database` is `"unknown"` if the `app_metadata` row is missing or has a different value.

## Register a sync account

### `POST /api/auth/register`

Creates a user, a device record and a session. Returns the sync code once; only its Argon2id hash is stored.

**Request body**

| Field | Type | Required | Rules |
| --- | --- | --- | --- |
| `username` | string | yes | 3 to 32 characters after trim/lowercase; matches `^[a-z0-9][a-z0-9_]{2,31}$` |
| `deviceId` | string | yes | Must be a UUID |
| `deviceName` | string | no | 1 to 80 characters after trim |

```json
{
  "username": "Giray",
  "deviceId": "11111111-1111-4111-8111-111111111111",
  "deviceName": "Tally PWA on MacIntel"
}
```

**Response `201`**

```json
{
  "user": {
    "id": "8c6d0f7e-3d6d-4a6a-9d65-6f0a9b2d4e11",
    "username": "giray"
  },
  "session": {
    "id": "b1e6d1a2-0d8c-4b2c-a1b2-4e0f8f9a7c33",
    "token": "0F3Q8Z9W6X2V4T7R1M5N8P0K3J6H9G2D4C7B0A3S5F8E1",
    "expiresAt": "2027-02-19T10:00:00.000Z"
  },
  "syncCode": "TALLY-7K3M-9Q2W-5R8T-1Y4U-6P0S-3D7F-2H"
}
```

**Errors**

| Status | `error` | Cause |
| --- | --- | --- |
| 400 | `invalid_request` | Zod validation failed |
| 403 | `registration_disabled` | `ALLOW_REGISTRATION=false` |
| 409 | `username_unavailable` | Username already exists, including concurrent race |
| 429 | `rate_limited` | Source exceeded attempt window or concurrency cap reached |

Registration limits default to 10 attempts per source IP per hour and 2 concurrent registrations; both are configurable in tests through `BuildServerOptions.registrationLimits`.

## Login

### `POST /api/auth/login`

Exchanges username and sync code for a new session on the given device. The sync code is normalized before validation and verification: trimmed, uppercased, optional `TALLY-` prefix handled, and `I`/`L` mapped to `1`, `O` mapped to `0`.

**Request body**

| Field | Type | Required | Rules |
| --- | --- | --- | --- |
| `username` | string | yes | Same username rules as registration |
| `syncCode` | string | yes | Valid `TALLY-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XX` Crockford code |
| `deviceId` | string | yes | Must be a UUID |
| `deviceName` | string | no | 1 to 80 characters after trim |

```json
{
  "username": "giray",
  "syncCode": "TALLY-7K3M-9Q2W-5R8T-1Y4U-6P0S-3D7F-2H",
  "deviceId": "22222222-2222-4222-8222-222222222222",
  "deviceName": "iPhone"
}
```

**Response `200`**

```json
{
  "user": {
    "id": "8c6d0f7e-3d6d-4a6a-9d65-6f0a9b2d4e11",
    "username": "giray"
  },
  "session": {
    "id": "0f82b2a1-5e6a-4d1f-9b43-8a2b1c3d4e55",
    "token": "2H8K4M6P1Q3R5S7T9V0W2X4Y6Z8A0B2C4D6E8F0G1H",
    "expiresAt": "2027-02-19T10:05:00.000Z"
  }
}
```

**Errors**

| Status | `error` | Cause |
| --- | --- | --- |
| 400 | `invalid_request` | Validation failed |
| 401 | `authentication_failed` | Unknown username or wrong sync code |
| 429 | `rate_limited` | 8 failures for this account from this source IP, or 20 failures from this source IP, within 15 minutes |

Successful logins and failed logins are recorded in `login_attempts`; only failures count toward limits. Failed attempts from one source IP do not block a different source IP.

## List sessions

### `GET /api/auth/sessions`

Requires bearer authentication. Returns sessions for the authenticated user ordered by `last_used_at` descending, including revoked sessions.

**Response `200`**

```json
{
  "sessions": [
    {
      "id": "0f82b2a1-5e6a-4d1f-9b43-8a2b1c3d4e55",
      "device_id": "22222222-2222-4222-8222-222222222222",
      "device_name": "iPhone",
      "created_at": "2026-12-21T10:05:00.000Z",
      "last_used_at": "2026-12-21T10:20:00.000Z",
      "expires_at": "2027-02-19T10:05:00.000Z",
      "revoked_at": null
    }
  ],
  "currentSessionId": "0f82b2a1-5e6a-4d1f-9b43-8a2b1c3d4e55"
}
```

**Errors**

| Status | `error` | Cause |
| --- | --- | --- |
| 401 | `authentication_failed` | Missing, unknown, revoked or expired token |

## Revoke a session

### `DELETE /api/auth/sessions/:id`

Requires bearer authentication. Sets `revoked_at` on the session when it belongs to the authenticated user.

**Response `200`**

```json
{ "ok": true }
```

**Errors**

| Status | `error` | Cause |
| --- | --- | --- |
| 401 | `authentication_failed` | Invalid bearer token |

Revoking an id that does not exist or belongs to another user still returns `{ "ok": true }` without changing another user's session.

## Logout

### `POST /api/auth/logout`

Requires bearer authentication. Revokes the current session.

**Request body:** `{}` (body is not read).

**Response `200`**

```json
{ "ok": true }
```

**Errors**

| Status | `error` | Cause |
| --- | --- | --- |
| 401 | `authentication_failed` | Missing or invalid bearer token |

## Client usage

The web client wraps these endpoints in `src/web/services/syncAuthService.ts`:

- `registerSyncAccount(username)` creates a local device profile, calls register, stores the returned sync account and returns the one-time sync code for display.
- `connectSyncAccount(username, syncCode)` formats the code uppercase, calls login and stores the session.
- `listSessions(account)` returns sessions and the current session id.
- `revokeSession(account, sessionId)` calls the delete endpoint.
- `disconnectSyncAccount({ forceLocal })` calls logout; a `401` is treated as already disconnected, while other network errors require explicit `forceLocal` acknowledgment before clearing local state.
- Errors are surfaced as `SyncAuthError` with friendly messages mapped from the API error codes (`username_unavailable`, `rate_limited`, `registration_disabled`, default authentication failure).

import type { DatabaseHandle } from "../db/sqlite.js";
import type { SessionTable, UserTable } from "../db/schema.js";
import {
  createId,
  generateSessionToken,
  generateSyncCode,
  hashSessionToken,
  hashSyncCode,
  verifySyncCode
} from "./credentials.js";
import type { LoginBody, RegisterBody } from "./schemas.js";

export interface AuthResult {
  user: { id: string; username: string };
  session: { id: string; token: string; expiresAt: string };
}

export interface RegisterResult extends AuthResult {
  syncCode: string;
}

export class AuthError extends Error {
  constructor(
    message: string,
    readonly statusCode: number,
    readonly code: "duplicate_username" | "invalid_credentials" | "rate_limited" | "unauthorized"
  ) {
    super(message);
  }
}

function addDays(date: Date, days: number): Date {
  const next = new Date(date);
  next.setDate(next.getDate() + days);
  return next;
}

async function createSession(database: DatabaseHandle, userId: string, deviceId: string, deviceName: string | undefined, sessionDays: number) {
  const token = generateSessionToken();
  const now = new Date();
  const session = {
    id: createId(),
    user_id: userId,
    token_hash: hashSessionToken(token),
    device_id: deviceId,
    device_name: deviceName ?? null,
    created_at: now.toISOString(),
    last_used_at: now.toISOString(),
    expires_at: addDays(now, sessionDays).toISOString(),
    revoked_at: null
  };
  await database.db.insertInto("sessions").values(session).execute();
  return { id: session.id, token, expiresAt: session.expires_at };
}

async function upsertDevice(database: DatabaseHandle, userId: string, deviceId: string, deviceName?: string) {
  const now = new Date().toISOString();
  await database.db
    .insertInto("devices")
    .values({
      id: createId(),
      user_id: userId,
      device_id: deviceId,
      name: deviceName ?? null,
      created_at: now,
      last_seen_at: now
    })
    .onConflict((oc) =>
      oc.columns(["user_id", "device_id"]).doUpdateSet({
        name: deviceName ?? null,
        last_seen_at: now
      })
    )
    .execute();
}

function isDuplicateUsernameError(error: unknown): boolean {
  if (!error || typeof error !== "object") return false;
  const candidate = error as { code?: unknown; message?: unknown; cause?: unknown };
  const code = typeof candidate.code === "string" ? candidate.code : "";
  const message = typeof candidate.message === "string" ? candidate.message : "";
  if (code === "SQLITE_CONSTRAINT_UNIQUE" && message.includes("users.normalized_username")) {
    return true;
  }
  if (message.includes("UNIQUE constraint failed: users.normalized_username")) {
    return true;
  }
  return candidate.cause ? isDuplicateUsernameError(candidate.cause) : false;
}

export async function registerUser(database: DatabaseHandle, body: RegisterBody, sessionDays: number): Promise<RegisterResult> {
  const existing = await database.db.selectFrom("users").select("id").where("normalized_username", "=", body.username).executeTakeFirst();
  if (existing) throw new AuthError("Username is unavailable.", 409, "duplicate_username");

  const syncCode = generateSyncCode();
  const now = new Date().toISOString();
  const user = {
    id: createId(),
    username: body.username,
    normalized_username: body.username,
    sync_code_hash: await hashSyncCode(syncCode),
    created_at: now,
    updated_at: now
  };

  try {
    await database.db.transaction().execute(async (trx) => {
      await trx.insertInto("users").values(user).execute();
    });
  } catch (error) {
    if (isDuplicateUsernameError(error)) {
      throw new AuthError("Username is unavailable.", 409, "duplicate_username");
    }
    throw error;
  }
  await upsertDevice(database, user.id, body.deviceId, body.deviceName);
  const session = await createSession(database, user.id, body.deviceId, body.deviceName, sessionDays);

  return { user: { id: user.id, username: user.username }, session, syncCode };
}

const LOGIN_ATTEMPT_WINDOW_MINUTES = 15;
const MAX_FAILURES_PER_ACCOUNT_PER_SOURCE = 8;
const MAX_FAILURES_PER_SOURCE = 20;

async function recentFailedAttempts(database: DatabaseHandle, normalizedUsername: string, ipAddress: string): Promise<{ account: number; source: number }> {
  const since = new Date(Date.now() - LOGIN_ATTEMPT_WINDOW_MINUTES * 60 * 1000).toISOString();
  const rows = await database.db
    .selectFrom("login_attempts")
    .select(["normalized_username"])
    .where("ip_address", "=", ipAddress)
    .where("created_at", ">=", since)
    .where("succeeded", "=", 0)
    .execute();
  return {
    account: rows.filter((row) => row.normalized_username === normalizedUsername).length,
    source: rows.length
  };
}

async function recordAttempt(database: DatabaseHandle, normalizedUsername: string, ipAddress: string, succeeded: boolean) {
  await database.db
    .insertInto("login_attempts")
    .values({
      id: createId(),
      normalized_username: normalizedUsername,
      ip_address: ipAddress,
      succeeded: succeeded ? 1 : 0,
      created_at: new Date().toISOString()
    })
    .execute();
}

export async function loginUser(database: DatabaseHandle, body: LoginBody, sessionDays: number, ipAddress: string): Promise<AuthResult> {
  const failures = await recentFailedAttempts(database, body.username, ipAddress);
  if (failures.account >= MAX_FAILURES_PER_ACCOUNT_PER_SOURCE || failures.source >= MAX_FAILURES_PER_SOURCE) {
    throw new AuthError("Too many login attempts.", 429, "rate_limited");
  }

  const user = await database.db.selectFrom("users").selectAll().where("normalized_username", "=", body.username).executeTakeFirst();
  const valid = user ? await verifySyncCode(user.sync_code_hash, body.syncCode) : false;
  await recordAttempt(database, body.username, ipAddress, valid);

  if (!user || !valid) {
    throw new AuthError("Username or sync code is incorrect.", 401, "invalid_credentials");
  }

  await upsertDevice(database, user.id, body.deviceId, body.deviceName);
  const session = await createSession(database, user.id, body.deviceId, body.deviceName, sessionDays);
  return { user: { id: user.id, username: user.username }, session };
}

export async function authenticateToken(database: DatabaseHandle, token: string): Promise<{ user: UserTable; session: SessionTable }> {
  const tokenHash = hashSessionToken(token);
  const session = await database.db.selectFrom("sessions").selectAll().where("token_hash", "=", tokenHash).executeTakeFirst();
  if (!session || session.revoked_at || new Date(session.expires_at) <= new Date()) {
    throw new AuthError("Authentication required.", 401, "unauthorized");
  }
  const user = await database.db.selectFrom("users").selectAll().where("id", "=", session.user_id).executeTakeFirst();
  if (!user) throw new AuthError("Authentication required.", 401, "unauthorized");
  await database.db.updateTable("sessions").set({ last_used_at: new Date().toISOString() }).where("id", "=", session.id).execute();
  return { user, session };
}

export async function revokeSession(database: DatabaseHandle, sessionId: string, userId: string) {
  await database.db
    .updateTable("sessions")
    .set({ revoked_at: new Date().toISOString() })
    .where("id", "=", sessionId)
    .where("user_id", "=", userId)
    .execute();
}

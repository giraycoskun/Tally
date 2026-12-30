import { db } from "../db/database";
import type { DeviceProfile, SyncAccount } from "../models/habit";

export interface AuthResponse {
  user: { id: string; username: string };
  session: { id: string; token: string; expiresAt: string };
  syncCode?: string;
}

export interface SessionSummary {
  id: string;
  device_id: string;
  device_name: string | null;
  created_at: string;
  last_used_at: string;
  expires_at: string;
  revoked_at: string | null;
}

export function formatSyncCode(code: string): string {
  return code.trim().toUpperCase();
}

export class SyncAuthError extends Error {
  constructor(
    message: string,
    readonly status: number,
    readonly code?: string
  ) {
    super(message);
    this.name = "SyncAuthError";
  }
}

export async function ensureDeviceProfile(): Promise<DeviceProfile> {
  const existing = await db.devices.get("device");
  if (existing) return existing;
  const platform = navigator.platform || "browser";
  const profile: DeviceProfile = {
    id: "device",
    deviceId: crypto.randomUUID(),
    name: `Tally PWA on ${platform}`,
    createdAt: new Date().toISOString()
  };
  await db.devices.put(profile);
  return profile;
}

export async function authFetch(path: string, init: RequestInit, token?: string) {
  let response: Response;
  try {
    response = await fetch(path, {
      ...init,
      headers: {
        "content-type": "application/json",
        ...(token ? { authorization: `Bearer ${token}` } : {}),
        ...init.headers
      }
    });
  } catch {
    throw new SyncAuthError("Sync server is unreachable. Start the Tally server and try again.", 0, "network");
  }
  const body = await response.json().catch(() => ({}));
  if (!response.ok) {
    const code = typeof body.error === "string" ? body.error : undefined;
    const message =
      code === "username_unavailable"
        ? "Username is unavailable."
        : code === "rate_limited"
          ? "Too many login attempts. Try again later."
          : code === "registration_disabled"
            ? "Registration is disabled on this server."
            : code === "invalid_request"
              ? "The server rejected the request."
              : "Authentication failed.";
    throw new SyncAuthError(message, response.status, code);
  }
  return body;
}

async function saveAccount(result: AuthResponse) {
  const account: SyncAccount = {
    id: "sync",
    username: result.user.username,
    userId: result.user.id,
    sessionId: result.session.id,
    sessionToken: result.session.token,
    expiresAt: result.session.expiresAt,
    connectedAt: new Date().toISOString()
  };
  await db.syncAccount.put(account);
  return account;
}

export async function registerSyncAccount(username: string): Promise<{ account: SyncAccount; syncCode: string }> {
  const device = await ensureDeviceProfile();
  const result = await authFetch("/api/auth/register", {
    method: "POST",
    body: JSON.stringify({ username, deviceId: device.deviceId, deviceName: device.name })
  }) as AuthResponse;
  if (!result.syncCode) throw new Error("Server did not return a sync code.");
  return { account: await saveAccount(result), syncCode: result.syncCode };
}

export async function connectSyncAccount(username: string, syncCode: string): Promise<SyncAccount> {
  const device = await ensureDeviceProfile();
  const result = await authFetch("/api/auth/login", {
    method: "POST",
    body: JSON.stringify({ username, syncCode: formatSyncCode(syncCode), deviceId: device.deviceId, deviceName: device.name })
  }) as AuthResponse;
  return saveAccount(result);
}

export async function disconnectSyncAccount(options: { forceLocal?: boolean } = {}) {
  const account = await db.syncAccount.get("sync");
  if (!account) return;
  try {
    await authFetch("/api/auth/logout", { method: "POST", body: "{}" }, account.sessionToken);
  } catch (error) {
    const sessionAlreadyInvalid = error instanceof SyncAuthError && error.status === 401;
    if (!sessionAlreadyInvalid && !options.forceLocal) {
      throw new Error(
        "Could not revoke this session on the sync server. Check the server connection and try again, or disconnect locally anyway."
      );
    }
  }
  await db.syncAccount.delete("sync");
}

export async function listSessions(account: SyncAccount): Promise<{ sessions: SessionSummary[]; currentSessionId: string }> {
  return authFetch("/api/auth/sessions", { method: "GET", headers: {} }, account.sessionToken) as Promise<{ sessions: SessionSummary[]; currentSessionId: string }>;
}

export async function revokeSession(account: SyncAccount, sessionId: string) {
  await authFetch(`/api/auth/sessions/${encodeURIComponent(sessionId)}`, { method: "DELETE", headers: {} }, account.sessionToken);
}

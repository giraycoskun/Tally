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

async function authFetch(path: string, init: RequestInit, token?: string) {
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
    throw new Error("Sync server is unreachable. Start the Tally server and try again.");
  }
  const body = await response.json().catch(() => ({}));
  if (!response.ok) {
    throw new Error(
      body.error === "username_unavailable"
        ? "Username is unavailable."
        : body.error === "rate_limited"
          ? "Too many login attempts. Try again later."
          : body.error === "registration_disabled"
            ? "Registration is disabled on this server."
            : "Authentication failed."
    );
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

export async function disconnectSyncAccount() {
  const account = await db.syncAccount.get("sync");
  if (account) {
    await authFetch("/api/auth/logout", { method: "POST", body: "{}" }, account.sessionToken).catch(() => undefined);
  }
  await db.syncAccount.delete("sync");
}

export async function listSessions(account: SyncAccount): Promise<{ sessions: SessionSummary[]; currentSessionId: string }> {
  return authFetch("/api/auth/sessions", { method: "GET", headers: {} }, account.sessionToken) as Promise<{ sessions: SessionSummary[]; currentSessionId: string }>;
}

export async function revokeSession(account: SyncAccount, sessionId: string) {
  await authFetch(`/api/auth/sessions/${encodeURIComponent(sessionId)}`, { method: "DELETE", headers: {} }, account.sessionToken);
}

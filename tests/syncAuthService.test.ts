import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { db } from "../src/web/db/database";
import type { SyncAccount } from "../src/web/models/habit";
import { disconnectSyncAccount } from "../src/web/services/syncAuthService";

const account: SyncAccount = {
  id: "sync",
  username: "giray",
  userId: "user-1",
  sessionId: "session-1",
  sessionToken: "TOKEN",
  expiresAt: "2026-12-31T00:00:00.000Z",
  connectedAt: "2026-02-01T00:00:00.000Z"
};

function jsonResponse(status: number, body: unknown) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" }
  });
}

describe("disconnectSyncAccount", () => {
  beforeEach(async () => {
    await db.syncAccount.clear();
    await db.syncAccount.put(account);
  });

  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it("deletes the local account after a confirmed server logout", async () => {
    const fetchMock = vi.fn().mockResolvedValue(jsonResponse(200, { ok: true }));
    vi.stubGlobal("fetch", fetchMock);

    await disconnectSyncAccount();

    expect(fetchMock).toHaveBeenCalledWith(
      "/api/auth/logout",
      expect.objectContaining({
        method: "POST",
        headers: expect.objectContaining({ authorization: "Bearer TOKEN" })
      })
    );
    expect(await db.syncAccount.get("sync")).toBeUndefined();
  });

  it("treats an already invalid session as disconnected", async () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(jsonResponse(401, { error: "authentication_failed" })));

    await disconnectSyncAccount();

    expect(await db.syncAccount.get("sync")).toBeUndefined();
  });

  it("keeps the local account when the server cannot be reached", async () => {
    vi.stubGlobal("fetch", vi.fn().mockRejectedValue(new Error("offline")));

    await expect(disconnectSyncAccount()).rejects.toThrow(/Could not revoke/);
    expect(await db.syncAccount.get("sync")).toEqual(account);
  });

  it("requires the explicit local fallback when server logout fails", async () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(jsonResponse(500, { error: "internal" })));

    await expect(disconnectSyncAccount()).rejects.toThrow(/Could not revoke/);
    expect(await db.syncAccount.get("sync")).toEqual(account);

    await disconnectSyncAccount({ forceLocal: true });
    expect(await db.syncAccount.get("sync")).toBeUndefined();
  });
});

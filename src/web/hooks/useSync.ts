import { useCallback, useEffect, useRef, useState } from "react";
import { db } from "../db/database";
import type { SyncAccount } from "../models/habit";
import { SyncAuthError } from "../services/syncAuthService";
import {
  replaceLocalDataWithAccount,
  SyncAccountMismatchError,
  syncWithAccount,
  type SyncSummary
} from "../services/syncService";

export interface SyncController {
  syncing: boolean;
  error: string | null;
  mismatch: { existingUserId: string; accountUserId: string } | null;
  lastSyncedAt: string | null;
  lastSummary: SyncSummary | null;
  syncNow: () => Promise<void>;
  replaceLocalData: () => Promise<void>;
}

function describeSyncError(error: unknown): string {
  if (error instanceof SyncAuthError) {
    if (error.status === 401) return "Your sync session has expired. Sign in again.";
    if (error.code === "network") return "Sync server is unreachable. Your changes stay on this device until the next sync.";
    return error.message;
  }
  if (error instanceof Error) return error.message;
  return "Sync failed. Your local data was not changed.";
}

export function useSync(syncAccount?: SyncAccount): SyncController {
  const [syncing, setSyncing] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [mismatch, setMismatch] = useState<{ existingUserId: string; accountUserId: string } | null>(null);
  const [lastSyncedAt, setLastSyncedAt] = useState<string | null>(null);
  const [lastSummary, setLastSummary] = useState<SyncSummary | null>(null);
  const inFlight = useRef(0);

  useEffect(() => {
    let active = true;
    if (!syncAccount) {
      setMismatch(null);
      setError(null);
      setLastSyncedAt(null);
      setLastSummary(null);
      return () => {
        active = false;
      };
    }
    void db.syncState
      .get("state")
      .then((state) => {
        if (active && state?.userId === syncAccount.userId) {
          setLastSyncedAt((current) => current ?? state.lastSyncedAt);
        }
      })
      .catch(() => undefined);
    return () => {
      active = false;
    };
  }, [syncAccount]);

  const syncNow = useCallback(async () => {
    if (!syncAccount) return;
    inFlight.current += 1;
    setSyncing(true);
    setError(null);
    try {
      const summary = await syncWithAccount(syncAccount);
      setLastSyncedAt(summary.lastSyncedAt);
      setLastSummary(summary);
      setMismatch(null);
    } catch (caught) {
      if (caught instanceof SyncAccountMismatchError) {
        setMismatch({ existingUserId: caught.existingUserId, accountUserId: caught.accountUserId });
      } else {
        setError(describeSyncError(caught));
      }
    } finally {
      inFlight.current -= 1;
      if (inFlight.current === 0) setSyncing(false);
    }
  }, [syncAccount]);

  const replaceLocalData = useCallback(async () => {
    if (!syncAccount) return;
    inFlight.current += 1;
    setSyncing(true);
    setError(null);
    try {
      const summary = await replaceLocalDataWithAccount(syncAccount);
      setLastSyncedAt(summary.lastSyncedAt);
      setLastSummary(summary);
      setMismatch(null);
    } catch (caught) {
      setError(describeSyncError(caught));
    } finally {
      inFlight.current -= 1;
      if (inFlight.current === 0) setSyncing(false);
    }
  }, [syncAccount]);

  useEffect(() => {
    if (!syncAccount) return;
    let lastAutomaticAttempt = 0;
    const runAutomatic = () => {
      const now = Date.now();
      if (now - lastAutomaticAttempt < 3000) return;
      lastAutomaticAttempt = now;
      void syncNow();
    };
    runAutomatic();
    const onOnline = () => runAutomatic();
    const onVisibility = () => {
      if (document.visibilityState === "visible") runAutomatic();
    };
    window.addEventListener("online", onOnline);
    window.addEventListener("focus", runAutomatic);
    document.addEventListener("visibilitychange", onVisibility);
    return () => {
      window.removeEventListener("online", onOnline);
      window.removeEventListener("focus", runAutomatic);
      document.removeEventListener("visibilitychange", onVisibility);
    };
  }, [syncAccount, syncNow]);

  return { syncing, error, mismatch, lastSyncedAt, lastSummary, syncNow, replaceLocalData };
}

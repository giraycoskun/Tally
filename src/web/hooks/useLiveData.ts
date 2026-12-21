import { useEffect, useState } from "react";
import { liveQuery } from "dexie";
import type { AppSettings, HabitWithEntries, SyncAccount } from "../models/habit";
import { defaultSettings } from "../models/habit";
import { db, ensureSettings, getHabitsWithEntries } from "../db/database";
import { ensureInitialSortOrder } from "../services/repository";

function nextBoundaryDelay(now: Date, daySwitchHour: number): number {
  const next = new Date(now);
  next.setHours(daySwitchHour, 0, 0, 0);
  if (next.getTime() <= now.getTime()) {
    next.setDate(next.getDate() + 1);
  }
  return Math.max(next.getTime() - now.getTime(), 1000);
}

function sameAccount(a?: SyncAccount, b?: SyncAccount): boolean {
  return (
    a?.username === b?.username &&
    a?.userId === b?.userId &&
    a?.sessionId === b?.sessionId &&
    a?.sessionToken === b?.sessionToken &&
    a?.expiresAt === b?.expiresAt &&
    a?.connectedAt === b?.connectedAt
  );
}

export function useTallyData() {
  const [habits, setHabits] = useState<HabitWithEntries[]>([]);
  const [settings, setSettings] = useState<AppSettings>(defaultSettings);
  const [syncAccount, setSyncAccount] = useState<SyncAccount | undefined>();
  const [loading, setLoading] = useState(true);
  const [clockTick, setClockTick] = useState(0);

  useEffect(() => {
    let active = true;
    const ready = { habits: false, settings: false, account: false };
    const updateLoading = () => {
      if (active && ready.habits && ready.settings && ready.account) setLoading(false);
    };

    void ensureSettings();
    const habitsSubscription = liveQuery(() => getHabitsWithEntries()).subscribe({
      next: (nextHabits) => {
        if (!active) return;
        setHabits(nextHabits);
        ready.habits = true;
        updateLoading();
      },
      error: (error) => console.error("Failed to observe habits", error)
    });
    const settingsSubscription = liveQuery(async () => (await db.settings.get("settings")) ?? defaultSettings).subscribe({
      next: (nextSettings) => {
        if (!active) return;
        setSettings(nextSettings);
        ready.settings = true;
        updateLoading();
      },
      error: (error) => console.error("Failed to observe settings", error)
    });
    const accountSubscription = liveQuery(() => db.syncAccount.get("sync")).subscribe({
      next: (nextAccount) => {
        if (!active) return;
        setSyncAccount((current) => (sameAccount(current, nextAccount) ? current : nextAccount));
        ready.account = true;
        updateLoading();
      },
      error: (error) => console.error("Failed to observe sync account", error)
    });

    return () => {
      active = false;
      habitsSubscription.unsubscribe();
      settingsSubscription.unsubscribe();
      accountSubscription.unsubscribe();
    };
  }, []);

  useEffect(() => {
    const refreshClock = () => setClockTick((tick) => tick + 1);
    const onVisibilityChange = () => {
      if (document.visibilityState === "visible") refreshClock();
    };
    window.addEventListener("focus", refreshClock);
    document.addEventListener("visibilitychange", onVisibilityChange);
    return () => {
      window.removeEventListener("focus", refreshClock);
      document.removeEventListener("visibilitychange", onVisibilityChange);
    };
  }, []);

  useEffect(() => {
    if (habits.length > 0) void ensureInitialSortOrder();
  }, [habits]);

  useEffect(() => {
    const timer = window.setTimeout(() => {
      setClockTick((tick) => tick + 1);
    }, nextBoundaryDelay(new Date(), settings.daySwitchHour));
    return () => window.clearTimeout(timer);
  }, [clockTick, settings.daySwitchHour]);

  const refresh = async () => {
    const [nextSettings, nextHabits, nextSyncAccount] = await Promise.all([
      ensureSettings(),
      getHabitsWithEntries(),
      db.syncAccount.get("sync")
    ]);
    setSettings(nextSettings);
    setHabits(nextHabits);
    setSyncAccount((current) => (sameAccount(current, nextSyncAccount) ? current : nextSyncAccount));
  };

  return { habits, settings, syncAccount, loading, refresh };
}

export async function updateSettings(patch: Partial<AppSettings>) {
  const current = await ensureSettings();
  await db.settings.put({ ...current, ...patch, id: "settings" });
}

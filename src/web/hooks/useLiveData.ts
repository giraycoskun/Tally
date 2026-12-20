import { useEffect, useState } from "react";
import type { AppSettings, HabitWithEntries, SyncAccount } from "../models/habit";
import { defaultSettings } from "../models/habit";
import { db, ensureSettings, getHabitsWithEntries } from "../db/database";

export function useTallyData() {
  const [habits, setHabits] = useState<HabitWithEntries[]>([]);
  const [settings, setSettings] = useState<AppSettings>(defaultSettings);
  const [syncAccount, setSyncAccount] = useState<SyncAccount | undefined>();
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let alive = true;
    async function refresh() {
      const [nextSettings, nextHabits, nextSyncAccount] = await Promise.all([ensureSettings(), getHabitsWithEntries(), db.syncAccount.get("sync")]);
      if (!alive) return;
      setSettings(nextSettings);
      setHabits(nextHabits);
      setSyncAccount(nextSyncAccount);
      setLoading(false);
    }
    void refresh();
    const id = window.setInterval(refresh, 700);
    return () => {
      alive = false;
      window.clearInterval(id);
    };
  }, []);

  return { habits, settings, syncAccount, loading, refresh: async () => {
    setSettings(await ensureSettings());
    setHabits(await getHabitsWithEntries());
    setSyncAccount(await db.syncAccount.get("sync"));
  } };
}

export async function updateSettings(patch: Partial<AppSettings>) {
  const current = await ensureSettings();
  await db.settings.put({ ...current, ...patch, id: "settings" });
}

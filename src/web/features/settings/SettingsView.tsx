import { AlertTriangle, Copy, Download, Link2, LogOut, Mail, RotateCcw, RefreshCw, Star, Upload } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import type { AppSettings, HabitWithEntries, SyncAccount, ThemeName } from "../../models/habit";
import { themeNames } from "../../theme/theme";
import { describeReminderLimits, requestReminderPermission } from "../../services/reminderService";
import { updateSettings } from "../../hooks/useLiveData";
import { downloadExport, importData } from "../../services/exportService";
import { resetAllData } from "../../services/repository";
import { connectSyncAccount, disconnectSyncAccount, listSessions, registerSyncAccount, revokeSession, type SessionSummary } from "../../services/syncAuthService";
import type { SyncController } from "../../hooks/useSync";

export function SettingsView({ habits, settings, syncAccount, sync, refresh }: { habits: HabitWithEntries[]; settings: AppSettings; syncAccount?: SyncAccount; sync: SyncController; refresh: () => void }) {
  const inputRef = useRef<HTMLInputElement>(null);
  const [confirmReset, setConfirmReset] = useState(false);
  const [confirmReplaceSync, setConfirmReplaceSync] = useState(false);
  const [syncMode, setSyncMode] = useState<"create" | "connect" | null>(null);
  const [syncCode, setSyncCode] = useState<string | null>(null);
  const [importError, setImportError] = useState<string | null>(null);
  const [disconnectError, setDisconnectError] = useState<string | null>(null);
  const [sessions, setSessions] = useState<SessionSummary[]>([]);
  const [currentSessionId, setCurrentSessionId] = useState<string | null>(null);
  const totalEntries = habits.reduce((sum, habit) => sum + habit.entries.length, 0);

  useEffect(() => {
    if (!syncAccount) {
      setSessions([]);
      return;
    }
    void listSessions(syncAccount).then((result) => {
      setSessions(result.sessions);
      setCurrentSessionId(result.currentSessionId);
    }).catch(() => setSessions([]));
  }, [syncAccount]);

  return (
    <main className="page settings-page">
      <header className="topbar"><h1>Settings</h1></header>

      <section className="settings-section">
        <h2>Appearance</h2>
        <span className="field-caption">Theme Color</span>
        <div className="theme-grid">
          {themeNames.map((theme) => (
            <button
              type="button"
              className={settings.selectedTheme === theme ? "theme-dot active" : "theme-dot"}
              key={theme}
              aria-label={theme}
              data-theme-preview={theme}
              onClick={async () => {
                await updateSettings({ selectedTheme: theme as ThemeName });
                refresh();
              }}
            />
          ))}
        </div>
      </section>

      <section className="settings-section">
        <h2>Day Boundary</h2>
        <label className="field">
          <span>Day Starts At</span>
          <select value={settings.daySwitchHour} onChange={async (e) => { await updateSettings({ daySwitchHour: Number(e.target.value) }); refresh(); }}>
            <option value={0}>Midnight (12:00 AM)</option>
            {[1, 2, 3, 4, 5, 6].map((hour) => <option key={hour} value={hour}>{hour}:00 AM</option>)}
          </select>
        </label>
        <p className="subtle">Set when a new day begins. Completing habits after midnight can count for the previous day.</p>
      </section>

      <section className="settings-section">
        <h2>Notifications</h2>
        <label className="toggle-row">
          <span>Enable Reminders</span>
          <input type="checkbox" checked={settings.notificationsEnabled} onChange={async (e) => {
            const enabled = e.target.checked;
            if (enabled) await requestReminderPermission();
            await updateSettings({ notificationsEnabled: enabled });
            refresh();
          }} />
        </label>
        <p className="subtle">{describeReminderLimits()}</p>
      </section>

      <section className="settings-section">
        <h2>Data</h2>
        <button type="button" className="row-button" onClick={() => void downloadExport()}><Download size={18} /> Export as JSON</button>
        <button type="button" className="row-button" onClick={() => inputRef.current?.click()}><Upload size={18} /> Import from JSON</button>
        <input
          ref={inputRef}
          className="visually-hidden"
          type="file"
          accept="application/json"
          onChange={async (event) => {
            const input = event.target;
            const file = input.files?.[0];
            if (!file) return;
            setImportError(null);
            try {
              const parsed: unknown = JSON.parse(await file.text());
              await importData(parsed);
              refresh();
            } catch (error) {
              setImportError(error instanceof Error ? error.message : "Import failed.");
            } finally {
              input.value = "";
            }
          }}
        />
        {importError ? <p className="form-error" role="alert">{importError}</p> : null}
      </section>

      <section className="settings-section">
        <h2>About</h2>
        <div className="settings-row"><span>Version</span><strong>{__APP_VERSION__}</strong></div>
        <div className="settings-row"><span>Habits</span><strong>{habits.length}</strong></div>
        <div className="settings-row"><span>Total Entries</span><strong>{totalEntries}</strong></div>
      </section>

      <section className="settings-section">
        <h2>Sync</h2>
        {syncAccount ? (
          <div className="sync-stack">
            <div className="settings-row"><span>Status</span><strong>Connected</strong></div>
            <div className="settings-row"><span>Username</span><strong>{syncAccount.username}</strong></div>
            <div className="settings-row"><span>Last Synced</span><strong>{sync.lastSyncedAt ? new Date(sync.lastSyncedAt).toLocaleString() : "Never"}</strong></div>
            <div className="settings-row"><span>Session Expires</span><strong>{new Date(syncAccount.expiresAt).toLocaleDateString()}</strong></div>
            <p className="subtle">Habits and completion history sync to your Tally server. Theme, day boundary, reminders and notification permission stay on this device. Manual export/import remains available below.</p>
            <button type="button" className="row-button" disabled={sync.syncing} onClick={() => void sync.syncNow()}><RefreshCw size={18} /> {sync.syncing ? "Syncing…" : "Sync Now"}</button>
            {sync.mismatch ? (
              <div className="sync-stack" role="alert">
                <p className="form-error"><AlertTriangle size={16} /> This browser's local data was last synced with a different account, so sync is paused to protect both accounts. Export local data first if you want to keep it.</p>
                <button type="button" className="danger-button" onClick={() => setConfirmReplaceSync(true)}>Replace Local Data with Account Data</button>
              </div>
            ) : null}
            {sync.error ? <p className="form-error" role="alert">{sync.error}</p> : null}
            <button type="button" className="row-button" onClick={async () => {
              const result = await listSessions(syncAccount);
              setSessions(result.sessions);
              setCurrentSessionId(result.currentSessionId);
            }}><RefreshCw size={18} /> Refresh Sessions</button>
            {sessions.length ? (
              <div className="session-list">
                {sessions.map((session) => (
                  <div className="session-row" key={session.id}>
                    <div>
                      <strong>{session.device_name ?? "Tally device"}{session.id === currentSessionId ? " (this device)" : ""}</strong>
                      <span>Last used {new Date(session.last_used_at).toLocaleString()}</span>
                    </div>
                    {!session.revoked_at ? (
                      <button type="button" className="text-button" onClick={async () => {
                        await revokeSession(syncAccount, session.id);
                        if (session.id === currentSessionId) await disconnectSyncAccount({ forceLocal: true });
                        refresh();
                      }}>Revoke</button>
                    ) : <small>Revoked</small>}
                  </div>
                ))}
              </div>
            ) : null}
            <button type="button" className="row-button" onClick={async () => {
              setDisconnectError(null);
              try {
                await disconnectSyncAccount();
                refresh();
              } catch (error) {
                setDisconnectError(error instanceof Error ? error.message : "Could not disconnect this device.");
              }
            }}><LogOut size={18} /> Disconnect This Device</button>
            {disconnectError ? (
              <div className="sync-stack" role="alert">
                <p className="form-error">{disconnectError}</p>
                <div className="button-row">
                  <button type="button" className="secondary-button" onClick={() => setDisconnectError(null)}>Cancel</button>
                  <button type="button" className="danger-button" onClick={async () => {
                    await disconnectSyncAccount({ forceLocal: true });
                    setDisconnectError(null);
                    refresh();
                  }}>Disconnect Locally Anyway</button>
                </div>
              </div>
            ) : null}
          </div>
        ) : (
          <div className="sync-stack">
            <p className="subtle">Tally works locally without an account. Enable sync to connect this browser to your self-hosted Tally server. Syncing requires signing in to a sync account; manual export/import works without one.</p>
            <button type="button" className="row-button" onClick={() => setSyncMode("create")}><Link2 size={18} /> Create Sync Account</button>
            <button type="button" className="row-button" onClick={() => setSyncMode("connect")}><Link2 size={18} /> Connect Existing Account</button>
          </div>
        )}
      </section>

      <section className="settings-section">
        <h2>Feedback</h2>
        <a className="row-button" href="mailto:feedback@tally.app"><Mail size={18} /> Send Feedback</a>
        <a className="row-button" href="https://apps.apple.com/app/tally" target="_blank" rel="noreferrer"><Star size={18} /> Rate on App Store</a>
      </section>

      <section className="settings-section">
        <button type="button" className="danger-button" onClick={() => setConfirmReset(true)}><RotateCcw size={17} /> Reset All Data</button>
      </section>

      {confirmReset ? (
        <div className="modal-backdrop" role="alertdialog" aria-modal="true">
          <div className="confirm-card">
            <h2>Reset All Data?</h2>
            <p>This permanently deletes all habits and history from this browser.{syncAccount ? " Sync is connected, so this reset also deletes those habits and history from your sync account and other devices on the next sync." : ""}</p>
            <div className="button-row">
              <button type="button" className="secondary-button" onClick={() => setConfirmReset(false)}>Cancel</button>
              <button type="button" className="danger-button" onClick={async () => { await resetAllData(); setConfirmReset(false); refresh(); }}>Reset</button>
            </div>
          </div>
        </div>
      ) : null}

      {confirmReplaceSync ? (
        <div className="modal-backdrop" role="alertdialog" aria-modal="true">
          <div className="confirm-card">
            <h2>Replace Local Data?</h2>
            <p>This deletes all habits and history on this browser and replaces them with the signed-in sync account's data. Export local data first if you need a copy. Your theme, day boundary and notification settings stay on this device.</p>
            <div className="button-row">
              <button type="button" className="secondary-button" onClick={() => setConfirmReplaceSync(false)}>Cancel</button>
              <button type="button" className="danger-button" onClick={async () => { setConfirmReplaceSync(false); await sync.replaceLocalData(); }}>Replace Local Data</button>
            </div>
          </div>
        </div>
      ) : null}

      {syncMode ? (
        <SyncAccountDialog
          mode={syncMode}
          onCancel={() => setSyncMode(null)}
          onCreated={(code) => {
            setSyncCode(code);
            setSyncMode(null);
            refresh();
          }}
          onConnected={() => {
            setSyncMode(null);
            refresh();
          }}
        />
      ) : null}

      {syncCode ? (
        <div className="modal-backdrop" role="dialog" aria-modal="true">
          <div className="confirm-card sync-code-card">
            <h2>Save Your Sync Code</h2>
            <p>You will need this code to connect Tally on another device. It is shown once and cannot be viewed again.</p>
            <strong>{syncCode}</strong>
            <div className="button-row">
              <button type="button" className="secondary-button" onClick={() => void navigator.clipboard.writeText(syncCode)}><Copy size={16} /> Copy Sync Code</button>
              <button type="button" className="primary-button" onClick={() => setSyncCode(null)}>Done</button>
            </div>
          </div>
        </div>
      ) : null}
    </main>
  );
}

function SyncAccountDialog({ mode, onCancel, onCreated, onConnected }: { mode: "create" | "connect"; onCancel: () => void; onCreated: (code: string) => void; onConnected: () => void }) {
  const [username, setUsername] = useState("");
  const [syncCode, setSyncCode] = useState("");
  const [error, setError] = useState("");

  return (
    <div className="modal-backdrop" role="dialog" aria-modal="true">
      <form className="confirm-card sync-form" onSubmit={async (event) => {
        event.preventDefault();
        setError("");
        try {
          if (mode === "create") {
            const result = await registerSyncAccount(username);
            onCreated(result.syncCode);
          } else {
            await connectSyncAccount(username, syncCode);
            onConnected();
          }
        } catch (err) {
          setError(err instanceof Error ? err.message : "Sync authentication failed.");
        }
      }}>
        <h2>{mode === "create" ? "Create Sync Account" : "Connect Existing Account"}</h2>
        <label className="field">
          <span>Username</span>
          <input value={username} onChange={(event) => setUsername(event.target.value)} autoComplete="username" required />
        </label>
        {mode === "connect" ? (
          <label className="field">
            <span>Sync code</span>
            <input value={syncCode} onChange={(event) => setSyncCode(event.target.value)} autoComplete="one-time-code" required />
          </label>
        ) : <p className="subtle">The server will generate a high-entropy sync code and show it once.</p>}
        {error ? <p className="form-error" role="alert">{error}</p> : null}
        <div className="button-row">
          <button type="button" className="secondary-button" onClick={onCancel}>Cancel</button>
          <button type="submit" className="primary-button">{mode === "create" ? "Create Account" : "Connect"}</button>
        </div>
      </form>
    </div>
  );
}

import { Plus } from "lucide-react";
import { useState } from "react";
import type { AppSettings, HabitWithEntries } from "../../models/habit";
import { ContributionGrid } from "../../components/ContributionGrid";
import { HabitForm } from "../../components/HabitForm";
import { lastSevenDaySummary } from "../../services/statistics";
import { completionProgressOn } from "../../services/habitLogic";
import { createHabit, reorderHabits, toggleHabitDate } from "../../services/repository";
import { SymbolIcon } from "../../components/SymbolIcon";
import { HabitCard } from "./HabitCard";
import { requestReminderPermission } from "../../services/reminderService";

export function HomeView({ habits, settings, refresh }: { habits: HabitWithEntries[]; settings: AppSettings; refresh: () => Promise<void> | void }) {
  const [adding, setAdding] = useState(false);
  const now = new Date();
  const completedToday = habits.filter((habit) => completionProgressOn(habit, now, settings.daySwitchHour) >= 1).length;
  const days = lastSevenDaySummary(habits, now, settings.daySwitchHour);

  async function moveHabit(habitId: string, offset: -1 | 1) {
    const ids = habits.map((habit) => habit.id);
    const from = ids.indexOf(habitId);
    const to = from + offset;
    if (from < 0 || to < 0 || to >= ids.length) return;
    [ids[from], ids[to]] = [ids[to], ids[from]];
    await reorderHabits(ids);
    await refresh();
  }

  return (
    <main className="page">
      <header className="topbar">
        <h1>Tally</h1>
        <button className="icon-action" type="button" aria-label="Add habit" onClick={() => setAdding(true)}>
          <Plus />
        </button>
      </header>

      {habits.length === 0 ? (
        <section className="empty-state">
          <div className="empty-icon"><Plus size={44} /></div>
          <h2>Start Your Journey</h2>
          <p>Create your first habit and begin building better routines one day at a time.</p>
          <button type="button" className="primary-button" onClick={() => setAdding(true)}>
            Add Habit
          </button>
        </section>
      ) : (
        <div className="stack">
          <section className="panel last-seven-panel">
            <h2>Last 7 Days</h2>
            <div className="day-summary">
              {days.map((day) => {
                const ratio = day.total ? day.completed / day.total : 0;
                return (
                  <div className="day-dot" key={day.date.toISOString()}>
                    <span>{day.date.toLocaleDateString(undefined, { weekday: "narrow" })}</span>
                    <strong>{day.date.getDate()}</strong>
                    <b style={{ backgroundColor: ratio ? `rgba(34,197,94,${Math.max(ratio, 0.18)})` : "var(--surface)" }}>{day.completed}</b>
                  </div>
                );
              })}
            </div>
          </section>

          <section className="today-panel">
            <div className="section-head">
              <h2>Today</h2>
              <strong className={completedToday === habits.length ? "success" : ""}>{completedToday}/{habits.length}</strong>
            </div>
            <div className="quick-row">
              {habits.map((habit) => {
                const progress = completionProgressOn(habit, now, settings.daySwitchHour);
                return (
                  <button
                    type="button"
                    className="quick-button"
                    key={habit.id}
                    aria-label={`Toggle ${habit.name} for today`}
                    onClick={async () => {
                      await toggleHabitDate(habit, now, settings.daySwitchHour);
                      await refresh();
                    }}
                    style={{ "--progress": progress, "--habit-color": habit.colorHex } as React.CSSProperties}
                  >
                    <span><SymbolIcon name={habit.icon} /></span>
                    <em>{habit.name}</em>
                  </button>
                );
              })}
            </div>
          </section>

          {habits.map((habit, index) => (
            <HabitCard
              habit={habit}
              key={habit.id}
              now={now}
              daySwitchHour={settings.daySwitchHour}
              onChanged={refresh}
              onMoveUp={habits.length > 1 && index > 0 ? () => moveHabit(habit.id, -1) : undefined}
              onMoveDown={habits.length > 1 && index < habits.length - 1 ? () => moveHabit(habit.id, 1) : undefined}
            />
          ))}

          <section className="panel overall-activity-panel">
            <h2>Overall Activity</h2>
            <ContributionGrid habits={habits} now={now} daySwitchHour={settings.daySwitchHour} />
          </section>
        </div>
      )}

      {adding ? (
        <div className="modal-backdrop" role="dialog" aria-modal="true">
          <HabitForm
            onCancel={() => setAdding(false)}
            onSubmit={async (values) => {
              if (values.reminderEnabled) await requestReminderPermission();
              await createHabit(values);
              setAdding(false);
              refresh();
            }}
          />
        </div>
      ) : null}
    </main>
  );
}

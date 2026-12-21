import { AlarmClock, BarChart3, Calendar, CalendarCheck, CheckCircle2, Flame, MoreHorizontal, Trash2, Trophy } from "lucide-react";
import { useNavigate, useParams } from "react-router-dom";
import { useState } from "react";
import { Area, CartesianGrid, ComposedChart, Line, ResponsiveContainer, Tooltip, XAxis, YAxis } from "recharts";
import type { AppSettings, HabitWithEntries } from "../../models/habit";
import { ContributionGrid } from "../../components/ContributionGrid";
import { HabitForm } from "../../components/HabitForm";
import { StatCard } from "../../components/StatCard";
import { SymbolIcon } from "../../components/SymbolIcon";
import { completionCountOn, completionRate, completionsBetween, currentStreak, frequencyLabel, isCompletedOn, longestStreak, totalCompletions, weeklyProgress, isWeeklyGoalMet, completionsThisWeek } from "../../services/habitLogic";
import { behaviorCurve } from "../../services/statistics";
import { deleteHabit, toggleHabitDate, updateHabit } from "../../services/repository";
import { recentActivity } from "../../services/exportService";
import { reminderText, requestReminderPermission } from "../../services/reminderService";
import { addDays, startOfEffectiveDay } from "../../utils/date";

export function HabitDetailView({ habits, settings, refresh }: { habits: HabitWithEntries[]; settings: AppSettings; refresh: () => void }) {
  const { id } = useParams();
  const navigate = useNavigate();
  const habit = habits.find((item) => item.id === id);
  const [editing, setEditing] = useState(false);
  const [confirmDelete, setConfirmDelete] = useState(false);
  const now = new Date();
  if (!habit) return <main className="page"><p>Habit not found.</p></main>;

  const todayCount = completionCountOn(habit, now, settings.daySwitchHour);
  const targetToday = habit.frequency === "Daily" ? habit.dailyTarget : 1;
  const completed = isCompletedOn(habit, now, settings.daySwitchHour);
  const end = startOfEffectiveDay(now, settings.daySwitchHour);
  const last7Start = addDays(end, -6);
  const last4Start = addDays(end, -27);
  const strengthData = behaviorCurve(habit, now, settings.daySwitchHour).map((point) => ({ day: point.day, [point.kind]: Math.round(point.strength * 100) }));
  const currentStrength = behaviorCurve(habit, now, settings.daySwitchHour).filter((point) => point.kind === "actual").at(-1)?.strength ?? 0;

  return (
    <main className="page detail-page">
      <header className="topbar">
        <button type="button" className="text-button" onClick={() => navigate("/app")}>Back</button>
        <h1>{habit.name}</h1>
        <button type="button" className="icon-action" aria-label="More actions" onClick={() => setEditing(true)}><MoreHorizontal /></button>
      </header>

      <section className="detail-hero">
        <span className="hero-symbol" style={{ color: habit.colorHex, backgroundColor: `${habit.colorHex}25` }}><SymbolIcon name={habit.icon} size={40} /></span>
        <span className="pill">{frequencyLabel(habit)}</span>
        <small>Created {new Date(habit.createdAt).toLocaleDateString(undefined, { month: "short", day: "numeric", year: "numeric" })}</small>
        <button
          className={completed ? "primary-button completed" : "primary-button muted"}
          type="button"
          onClick={async () => {
            await toggleHabitDate(habit, now, settings.daySwitchHour);
            await refresh();
          }}
        >
          <CheckCircle2 size={18} /> {habit.frequency === "Daily" ? (completed ? `Completed Today (${Math.min(todayCount, targetToday)}/${targetToday})` : `Complete ${Math.min(todayCount, targetToday)}/${targetToday}`) : completed ? "Completed Today" : "Mark as Complete"}
        </button>
      </section>

      {habit.frequency === "Weekly" ? (
        <section className="panel">
          <div className="section-head">
            <h2>This Week</h2>
            <strong className={isWeeklyGoalMet(habit, now, settings.daySwitchHour) ? "success" : ""}>{completionsThisWeek(habit, now, settings.daySwitchHour)}/{habit.targetPerWeek}</strong>
          </div>
          <div className="progress-track"><span style={{ width: `${weeklyProgress(habit, now, settings.daySwitchHour) * 100}%`, backgroundColor: isWeeklyGoalMet(habit, now, settings.daySwitchHour) ? "#22c55e" : habit.colorHex }} /></div>
        </section>
      ) : null}

      <section className="stats-grid">
        <StatCard title={habit.frequency === "Daily" ? "Day Streak" : "Week Streak"} value={`${currentStreak(habit, now, settings.daySwitchHour)}`} icon={<Flame />} color="#fb923c" />
        <StatCard title="Longest Streak" value={`${longestStreak(habit, now, settings.daySwitchHour)}`} icon={<Trophy />} color="#facc15" />
        <StatCard title="Completion Rate" value={`${Math.trunc(completionRate(habit, now, settings.daySwitchHour))}%`} icon={<BarChart3 />} color="#60a5fa" />
        <StatCard title="Total Completions" value={`${totalCompletions(habit)}`} icon={<CheckCircle2 />} color="#22c55e" />
        <StatCard title="Last 7 Days" value={`${completionsBetween(habit, last7Start, end)}/${habit.frequency === "Daily" ? habit.dailyTarget * 7 : habit.targetPerWeek}`} icon={<CalendarCheck />} color={habit.colorHex} />
        <StatCard title="Last 4 Weeks" value={`${completionsBetween(habit, last4Start, end)}/${habit.frequency === "Daily" ? habit.dailyTarget * 28 : habit.targetPerWeek * 4}`} icon={<Calendar />} color={habit.colorHex} />
      </section>

      <section className="panel">
        <h2>Behavior Curve</h2>
        <div className="chart-frame">
          <ResponsiveContainer>
            <ComposedChart data={strengthData}>
              <CartesianGrid stroke="rgba(255,255,255,.08)" />
              <XAxis dataKey="day" stroke="var(--light)" tickLine={false} />
              <YAxis domain={[0, 100]} stroke="var(--light)" tickFormatter={(v) => `${v}%`} width={42} />
              <Tooltip contentStyle={{ background: "var(--dark)", border: "1px solid var(--medium)", color: "white" }} />
              <Line type="monotone" dataKey="ideal" stroke="var(--light)" strokeDasharray="4 4" dot={false} connectNulls />
              <Area type="monotone" dataKey="actual" fill={habit.colorHex} fillOpacity={0.12} stroke={habit.colorHex} strokeWidth={3} connectNulls />
              <Line type="monotone" dataKey="projected" stroke={habit.colorHex} strokeDasharray="6 4" dot={false} connectNulls />
            </ComposedChart>
          </ResponsiveContainer>
        </div>
        <p className="subtle">Current Strength: <b className={currentStrength >= 0.66 ? "success" : currentStrength >= 0.33 ? "warning" : "danger"}>{Math.trunc(currentStrength * 100)}%</b></p>
      </section>

      <section className="panel reminder-panel">
        <h2>Reminder</h2>
        <p><AlarmClock size={18} /> {reminderText(habit)}</p>
      </section>

      <section className="panel">
        <h2>Activity</h2>
        <ContributionGrid habit={habit} now={now} daySwitchHour={settings.daySwitchHour} onDateTap={async (date) => {
          await toggleHabitDate(habit, date, settings.daySwitchHour);
          await refresh();
        }} />
      </section>

      <section className="panel">
        <h2>Recent Activity</h2>
        <div className="activity-list">
          {recentActivity(habit).map((item, index) => (
            <div key={`${item.type}-${item.date}-${index}`}>
              <span className={item.type === "created" ? "activity-dot muted-dot" : "activity-dot"} style={{ backgroundColor: item.type === "created" ? "var(--light)" : habit.colorHex }} />
              <span>{item.type === "created" ? "Created" : new Date(item.date).toLocaleDateString()}</span>
              <small>{item.type === "created" ? new Date(item.date).toLocaleDateString() : "Completed"}</small>
            </div>
          ))}
        </div>
      </section>

      <section className="danger-zone">
        <button type="button" className="danger-button" onClick={() => setConfirmDelete(true)}><Trash2 size={16} /> Delete Habit</button>
      </section>

      {editing ? (
        <div className="modal-backdrop" role="dialog" aria-modal="true">
          <HabitForm habit={habit} onCancel={() => setEditing(false)} onSubmit={async (values) => {
            if (values.reminderEnabled) await requestReminderPermission();
            await updateHabit(habit, values);
            setEditing(false);
            refresh();
          }} />
        </div>
      ) : null}

      {confirmDelete ? (
        <div className="modal-backdrop" role="alertdialog" aria-modal="true">
          <div className="confirm-card">
            <h2>Delete Habit?</h2>
            <p>This will permanently delete "{habit.name}" and all its history.</p>
            <div className="button-row">
              <button type="button" className="secondary-button" onClick={() => setConfirmDelete(false)}>Cancel</button>
              <button type="button" className="danger-button" onClick={async () => { await deleteHabit(habit.id); navigate("/app"); refresh(); }}>Delete</button>
            </div>
          </div>
        </div>
      ) : null}
    </main>
  );
}

import { BarChart3, Calendar, CheckCircle2, Flame, TrendingUp, Trophy, Waves } from "lucide-react";
import { Area, CartesianGrid, Line, ResponsiveContainer, Tooltip, XAxis, YAxis, ComposedChart, ReferenceLine } from "recharts";
import type { AppSettings, HabitWithEntries } from "../../models/habit";
import { ContributionGrid } from "../../components/ContributionGrid";
import { StatCard } from "../../components/StatCard";
import { SymbolIcon } from "../../components/SymbolIcon";
import { appStats } from "../../services/statistics";
import { completionRate } from "../../services/habitLogic";

export function StatisticsView({ habits, settings }: { habits: HabitWithEntries[]; settings: AppSettings }) {
  const now = new Date();
  const stats = appStats(habits, now, settings.daySwitchHour);
  const targetPerDay = stats.weeklyTarget ? stats.weeklyTarget / 7 : 0;
  return (
    <main className="page">
      <header className="topbar"><h1>Statistics</h1></header>
      <section className="stats-grid">
        <StatCard title="Today" value={`${stats.habitsCompletedToday}/${habits.length}`} icon={<Calendar />} color="#60a5fa" />
        <StatCard title="Total Completions" value={`${stats.totalCompletions}`} icon={<CheckCircle2 />} color="#22c55e" />
        <StatCard title="Avg. Completion" value={`${Math.trunc(stats.averageCompletionRate)}%`} icon={<BarChart3 />} color="var(--primary)" />
        <StatCard title="4W Avg" value={`${Math.trunc(stats.fourWeekAverage * 100)}%`} icon={<Waves />} color="var(--primary)" />
        <StatCard title="Best Streak" value={`${stats.bestStreak} days`} icon={<Flame />} color="#fb923c" />
        <StatCard title="Consistency 30d" value={`${Math.trunc(stats.consistencyLast30Days * 100)}%`} icon={<TrendingUp />} color="#2dd4bf" />
      </section>

      <section className="panel">
        <h2>This Week</h2>
        <p className="subtle">Goal: {stats.weeklyTarget}x/week · Achieved: {stats.weeklyCompletions}/{stats.weeklyTarget} · Ratio: {Math.trunc(stats.weeklyGoalRatio * 100)}%</p>
        <div className="chart-frame">
          <ResponsiveContainer>
            <ComposedChart data={stats.weekly.map((day) => ({ ...day, label: day.label }))}>
              <CartesianGrid stroke="rgba(255,255,255,.08)" />
              <XAxis dataKey="label" stroke="var(--light)" tickLine={false} />
              <YAxis stroke="var(--light)" allowDecimals={false} width={32} />
              <Tooltip contentStyle={{ background: "var(--dark)", border: "1px solid var(--medium)", color: "white" }} />
              <Area dataKey="count" fill="#22c55e" fillOpacity={0.18} stroke="#22c55e" />
              <Line dataKey="count" stroke="#22c55e" strokeWidth={3} />
              {targetPerDay > 0 ? <ReferenceLine y={targetPerDay} stroke="var(--light)" strokeDasharray="4 4" label="Goal" /> : null}
            </ComposedChart>
          </ResponsiveContainer>
        </div>
      </section>

      <section className="panel">
        <h2>Habit Rankings</h2>
        {habits.length === 0 ? <p className="subtle">No habits yet</p> : (
          <div className="ranking-list">
            {stats.rankings.map((habit) => {
              const rate = completionRate(habit, now, settings.daySwitchHour);
              return (
                <div className="rank-row" key={habit.id}>
                  <SymbolIcon name={habit.icon} />
                  <strong>{habit.name}</strong>
                  <span className={rate >= 70 ? "success" : rate >= 40 ? "warning" : "danger"}>{Math.trunc(rate)}%</span>
                  <div className="mini-track"><b style={{ width: `${rate}%`, backgroundColor: habit.colorHex }} /></div>
                </div>
              );
            })}
          </div>
        )}
      </section>

      <section className="panel">
        <h2>Overall Activity</h2>
        <ContributionGrid habits={habits} now={now} daySwitchHour={settings.daySwitchHour} />
      </section>

      <section className="panel compact-note">
        <Trophy size={18} />
        <span>Statistics are calculated from local IndexedDB history and respect the configured day boundary.</span>
      </section>
    </main>
  );
}

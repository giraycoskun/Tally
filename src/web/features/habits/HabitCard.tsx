import { BarChart3, CalendarCheck, Check, ChevronDown, ChevronUp, Flame, Plus } from "lucide-react";
import { Link } from "react-router-dom";
import type { HabitWithEntries } from "../../models/habit";
import { completionCountOn, completionProgressOn, completionRate, completionsThisWeek, currentStreak, frequencyLabel, isCompletedOn, isWeeklyGoalMet } from "../../services/habitLogic";
import { toggleHabitDate } from "../../services/repository";
import { ContributionGrid } from "../../components/ContributionGrid";
import { SymbolIcon } from "../../components/SymbolIcon";

export function HabitCard({ habit, now, daySwitchHour, onChanged, onMoveUp, onMoveDown }: {
  habit: HabitWithEntries;
  now: Date;
  daySwitchHour: number;
  onChanged: () => Promise<void> | void;
  onMoveUp?: () => Promise<void> | void;
  onMoveDown?: () => Promise<void> | void;
}) {
  const completed = isCompletedOn(habit, now, daySwitchHour);
  const progress = completionProgressOn(habit, now, daySwitchHour);
  const todayCount = completionCountOn(habit, now, daySwitchHour);
  return (
    <article className="habit-card">
      <div className="habit-row">
        <Link to={`/app/habits/${habit.id}`} className="habit-link">
          <span className="habit-symbol" style={{ color: habit.colorHex, backgroundColor: `${habit.colorHex}2d` }}>
            <SymbolIcon name={habit.icon} />
          </span>
          <span className="habit-copy">
            <span className="title-line">
              <strong>{habit.name}</strong>
              <em>{frequencyLabel(habit)}</em>
            </span>
            <span className="meta-line">
              <span><Flame size={14} /> {currentStreak(habit, now, daySwitchHour)}</span>
              {habit.frequency === "Weekly" ? (
                <span className={isWeeklyGoalMet(habit, now, daySwitchHour) ? "success" : ""}><CalendarCheck size={14} /> {completionsThisWeek(habit, now, daySwitchHour)}/{habit.targetPerWeek}</span>
              ) : habit.dailyTarget > 1 ? (
                <span><CalendarCheck size={14} /> {todayCount}/{habit.dailyTarget} today</span>
              ) : (
                <span><BarChart3 size={14} /> {Math.trunc(completionRate(habit, now, daySwitchHour))}%</span>
              )}
            </span>
          </span>
        </Link>
        {onMoveUp || onMoveDown ? (
          <div className="reorder-controls">
            <button
              type="button"
              className="reorder-button"
              aria-label={`Move ${habit.name} up`}
              disabled={!onMoveUp}
              onClick={() => { void onMoveUp?.(); }}
            >
              <ChevronUp size={16} />
            </button>
            <button
              type="button"
              className="reorder-button"
              aria-label={`Move ${habit.name} down`}
              disabled={!onMoveDown}
              onClick={() => { void onMoveDown?.(); }}
            >
              <ChevronDown size={16} />
            </button>
          </div>
        ) : null}
        <button
          type="button"
          className="complete-button"
          aria-label={`Toggle ${habit.name} for today`}
          onClick={async () => {
            await toggleHabitDate(habit, now, daySwitchHour);
            await onChanged();
          }}
          style={{ "--progress": progress, "--habit-color": habit.colorHex } as React.CSSProperties}
        >
          {completed ? <Check size={19} /> : <Plus size={19} />}
        </button>
      </div>
      <ContributionGrid habit={habit} now={now} daySwitchHour={daySwitchHour} compact />
    </article>
  );
}

import { useEffect, useMemo, useRef, useState } from "react";
import type { HabitWithEntries } from "../models/habit";
import { contributionGridForHabit, overallContributionGrid } from "../services/statistics";
import { completionsBetween } from "../services/habitLogic";
import { addDays } from "../utils/date";

function gridSizing(width: number, compact: boolean) {
  const gap = width < 380 ? 2 : 3;
  const cellSize = compact ? Math.max(10, Math.min(13, Math.floor(width / 34))) : Math.max(10, Math.min(15, Math.floor(width / 46)));
  const available = Math.max(width - 2, 120);
  const weekWidth = cellSize + gap + 4;
  const weeks = Math.floor((available + gap) / weekWidth);
  return {
    cellSize,
    gap,
    weeks: Math.max(compact ? 7 : 12, Math.min(compact ? 28 : 42, weeks))
  };
}

function rgbaColor(hex: string, alpha: number): string {
  const normalized = hex.replace("#", "");
  if (!/^[0-9a-fA-F]{6}$/.test(normalized)) return hex;
  const red = Number.parseInt(normalized.slice(0, 2), 16);
  const green = Number.parseInt(normalized.slice(2, 4), 16);
  const blue = Number.parseInt(normalized.slice(4, 6), 16);
  return `rgba(${red}, ${green}, ${blue}, ${Math.max(0, Math.min(alpha, 1))})`;
}

export function ContributionGrid({
  habit,
  habits,
  now,
  daySwitchHour,
  onDateTap,
  compact = false
}: {
  habit?: HabitWithEntries;
  habits?: HabitWithEntries[];
  now: Date;
  daySwitchHour: number;
  onDateTap?: (date: Date) => void;
  compact?: boolean;
}) {
  const wrapRef = useRef<HTMLDivElement | null>(null);
  const [width, setWidth] = useState(0);
  useEffect(() => {
    const node = wrapRef.current;
    if (!node) return;
    const observer = new ResizeObserver(([entry]) => setWidth(entry.contentRect.width));
    observer.observe(node);
    setWidth(node.getBoundingClientRect().width);
    return () => observer.disconnect();
  }, []);
  const sizing = useMemo(() => gridSizing(width || (compact ? 320 : 480), compact), [compact, width]);
  const weeks = sizing.weeks;
  const grid = habit ? contributionGridForHabit(habit, weeks, now, daySwitchHour) : overallContributionGrid(habits ?? [], weeks, now, daySwitchHour);
  return (
    <div
      className="contribution-wrap"
      ref={wrapRef}
      role="grid"
      aria-label={habit ? `${habit.name} activity grid` : "Overall activity grid"}
      style={{ "--cell-size": `${sizing.cellSize}px`, "--cell-gap": `${sizing.gap}px` } as React.CSSProperties}
    >
      {grid.map((week, weekIndex) => {
        const weekGoalMet = habit?.frequency === "Weekly" && completionsBetween(habit, week[0].date, addDays(week[0].date, 6)) >= habit.targetPerWeek;
        return (
          <div className={weekGoalMet ? "contribution-week is-met" : "contribution-week"} key={weekIndex}>
            {week.map((cell) => {
              const label = `${cell.date.toLocaleDateString(undefined, { weekday: "long", month: "short", day: "numeric" })}: ${cell.count} completion${cell.count === 1 ? "" : "s"}`;
              const intensity = habit ? (cell.completed ? 1 : cell.progress > 0 ? 0.2 + 0.6 * cell.progress : 0) : cell.progress;
              const activeColor = habit?.colorHex ?? "#22c55e";
              return (
                <button
                  className={[
                    "contribution-cell",
                    cell.today ? "is-today" : "",
                    intensity > 0 ? "is-active" : "",
                    cell.completed ? "is-complete" : ""
                  ].filter(Boolean).join(" ")}
                  type="button"
                  key={cell.date.toISOString()}
                  title={label}
                  aria-label={label}
                  disabled={!onDateTap || cell.future}
                  onClick={() => onDateTap?.(cell.date)}
                  style={{
                    backgroundColor: cell.future ? "var(--surface)" : intensity > 0 ? rgbaColor(activeColor, cell.completed ? 1 : Math.max(intensity, 0.28)) : "var(--dark)",
                    borderColor: cell.today || weekGoalMet ? activeColor : "transparent"
                  }}
                />
              );
            })}
          </div>
        );
      })}
    </div>
  );
}

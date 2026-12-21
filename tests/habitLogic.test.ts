import { describe, expect, it } from "vitest";
import type { HabitWithEntries } from "../src/web/models/habit";
import { completionCountOn, completionProgressOn, completionRate, currentStreak, longestStreak, isWeeklyGoalMet, toggleCompletion, weeklyProgress } from "../src/web/services/habitLogic";
import { contributionGridForHabit, appStats, behaviorCurve } from "../src/web/services/statistics";
import { startOfEffectiveDay, toStoredDay } from "../src/web/utils/date";

function day(year: number, month: number, date: number, hour = 0) {
  return new Date(year, month - 1, date, hour, 0, 0);
}

function habit(entries: Array<[Date, boolean, number]> = [], patch: Partial<HabitWithEntries> = {}): HabitWithEntries {
  return {
    id: "habit-1",
    name: "Read",
    icon: "book.fill",
    colorHex: "#4CAF50",
    createdAt: day(2026, 2, 1).toISOString(),
    reminderTime: null,
    reminderTimes: [],
    reminderEnabled: false,
    frequency: "Daily",
    targetPerWeek: 7,
    dailyTarget: 1,
    sortOrder: 0,
    reminderType: "Single",
    periodicStartTime: null,
    periodicEndTime: null,
    periodicIntervalHours: 2,
    entries: entries.map(([date, completed, count], index) => ({ id: `e-${index}`, habitId: "habit-1", date: date.toISOString(), completed, count })),
    ...patch
  };
}

describe("date boundary", () => {
  it("treats pre-boundary timestamps as the previous effective day", () => {
    expect(toStoredDay(day(2026, 2, 5, 2), 3)).toBe("2026-02-04");
    expect(toStoredDay(day(2026, 2, 5, 4), 3)).toBe("2026-02-05");
    expect(startOfEffectiveDay(day(2026, 2, 5, 0), 3).getDate()).toBe(5);
  });
});

describe("habit completion", () => {
  it("increments daily target habits, then toggles back to incomplete", () => {
    const target = habit([], { dailyTarget: 2 });
    const first = toggleCompletion(target, day(2026, 2, 5, 12), 0);
    const withFirst = { ...target, entries: [first.entry] };
    expect(first.entry.completed).toBe(false);
    expect(completionProgressOn(withFirst, day(2026, 2, 5), 0)).toBe(0.5);
    const second = toggleCompletion(withFirst, day(2026, 2, 5, 12), 0);
    expect(second.entry.count).toBe(2);
    expect(second.entry.completed).toBe(true);
    const off = toggleCompletion({ ...target, entries: [second.entry] }, day(2026, 2, 5, 12), 0);
    expect(off.entry.count).toBe(0);
    expect(off.entry.completed).toBe(false);
  });

  it("calculates current and longest daily streaks", () => {
    const h = habit([
      [day(2026, 2, 1), true, 1],
      [day(2026, 2, 3), true, 1],
      [day(2026, 2, 4), true, 1],
      [day(2026, 2, 5), true, 1]
    ]);
    expect(currentStreak(h, day(2026, 2, 5, 12), 0)).toBe(3);
    expect(longestStreak(h, day(2026, 2, 5, 12), 0)).toBe(3);
  });

  it("requires daily target counts for completed state", () => {
    const h = habit([[day(2026, 2, 5), false, 1]], { dailyTarget: 2 });
    expect(completionCountOn(h, day(2026, 2, 5), 0)).toBe(1);
    expect(completionProgressOn(h, day(2026, 2, 5), 0)).toBe(0.5);
    expect(currentStreak(h, day(2026, 2, 5), 0)).toBe(0);
  });

  it("calculates weekly streaks by weeks meeting target", () => {
    const h = habit([
      [day(2026, 2, 15), true, 1],
      [day(2026, 2, 16), true, 1],
      [day(2026, 2, 22), true, 1],
      [day(2026, 2, 23), true, 1]
    ], { frequency: "Weekly", targetPerWeek: 2 });
    expect(currentStreak(h, day(2026, 2, 24), 0)).toBe(2);
    expect(longestStreak(h, day(2026, 2, 24), 0)).toBe(2);
  });

  it("aggregates weekly streak totals across sparse weeks", () => {
    const h = habit([
      [day(2026, 2, 1), true, 1],
      [day(2026, 2, 8), true, 1],
      [day(2026, 2, 9), true, 1],
      [day(2026, 2, 15), true, 1],
      [day(2026, 2, 16), true, 1],
      [day(2026, 2, 22), true, 1],
      [day(2026, 2, 23), true, 1]
    ], { frequency: "Weekly", targetPerWeek: 2 });
    expect(currentStreak(h, day(2026, 2, 24), 0)).toBe(3);
    expect(longestStreak(h, day(2026, 2, 24), 0)).toBe(3);
  });

  it("caps completion rate at 100 percent", () => {
    const h = habit([[day(2026, 2, 1), true, 4]], { dailyTarget: 1 });
    expect(completionRate(h, day(2026, 2, 1), 0)).toBe(100);
  });

  it("uses effective days for the daily completion rate", () => {
    const h = habit([[day(2026, 2, 4, 12), true, 1]], { createdAt: day(2026, 2, 4, 10).toISOString() });
    expect(completionRate(h, day(2026, 2, 5, 2), 3)).toBe(100);
    expect(completionRate(h, day(2026, 2, 5, 4), 3)).toBe(50);
  });

  it("handles non-positive weekly targets without looping or dividing by zero", () => {
    const h = habit([[day(2026, 2, 5), true, 1]], { frequency: "Weekly", targetPerWeek: 0 });
    expect(currentStreak(h, day(2026, 2, 5), 0)).toBe(0);
    expect(longestStreak(h, day(2026, 2, 5), 0)).toBe(0);
    expect(isWeeklyGoalMet(h, day(2026, 2, 5), 0)).toBe(false);
    expect(weeklyProgress(h, day(2026, 2, 5), 0)).toBe(0);
    expect(completionRate(h, day(2026, 2, 5), 0)).toBe(0);
    expect(() => appStats([h], day(2026, 2, 5), 0)).not.toThrow();
  });
});

describe("statistics", () => {
  it("generates a week-column contribution grid with actual history", () => {
    const h = habit([[day(2026, 2, 5), true, 1]]);
    const grid = contributionGridForHabit(h, 4, day(2026, 2, 5), 0);
    expect(grid).toHaveLength(4);
    expect(grid.flat().find((cell) => cell.date.getDate() === 5)?.completed).toBe(true);
  });

  it("uses the first duplicate-day entry for grid counts", () => {
    const h = habit([[day(2026, 2, 5), false, 1], [day(2026, 2, 5), true, 3]], { dailyTarget: 2 });
    const grid = contributionGridForHabit(h, 1, day(2026, 2, 5), 0);
    const cell = grid.flat().find((candidate) => candidate.date.getDate() === 5);
    expect(cell?.count).toBe(1);
    expect(cell?.progress).toBe(0.5);
    expect(cell?.completed).toBe(false);
  });

  it("projects weekly habit strength at week boundaries like iOS", () => {
    const h = habit([
      [day(2026, 2, 1), true, 1],
      [day(2026, 2, 2), true, 1],
      [day(2026, 2, 8), true, 1],
      [day(2026, 2, 9), true, 1]
    ], { frequency: "Weekly", targetPerWeek: 2 });
    const projected = behaviorCurve(h, day(2026, 2, 10, 12), 0).filter((point) => point.kind === "projected");
    const beforeBoundary = projected.find((point) => point.day === 13);
    const atBoundary = projected.find((point) => point.day === 14);

    expect(beforeBoundary?.strength).toBeCloseTo(0.1728, 6);
    expect(atBoundary?.strength).toBeCloseTo(0.1728 + 0.12 * (1 - 0.1728), 6);
  });

  it("summarizes app statistics from real entries", () => {
    const h = habit([[day(2026, 2, 5), true, 1]]);
    const stats = appStats([h], day(2026, 2, 5), 0);
    expect(stats.totalCompletions).toBe(1);
    expect(stats.habitsCompletedToday).toBe(1);
  });
});

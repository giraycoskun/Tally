import type { HabitWithEntries } from "../models/habit";
import { addDays, differenceInLocalDays, startOfEffectiveDay, startOfEffectiveWeek, toStoredDay } from "../utils/date";
import {
  completionCountOn,
  completionProgressOn,
  completionRate,
  completionSummaryForDay,
  completionsBetween,
  indexEntriesByDay,
  longestStreak,
  positiveWeeklyTarget,
  totalCompletions
} from "./habitLogic";

export interface DaySummary {
  date: Date;
  completed: number;
  total: number;
}

export interface ContributionCellData {
  date: Date;
  count: number;
  progress: number;
  completed: boolean;
  future: boolean;
  today: boolean;
}

export interface BehaviorPoint {
  day: number;
  strength: number;
  kind: "actual" | "ideal" | "projected";
}

export function lastSevenDaySummary(habits: HabitWithEntries[], now: Date, daySwitchHour: number): DaySummary[] {
  const today = startOfEffectiveDay(now, daySwitchHour);
  return Array.from({ length: 7 }, (_, index) => {
    const date = addDays(today, index - 6);
    return {
      date,
      completed: habits.filter((habit) => completionProgressOn(habit, date, daySwitchHour) >= 1).length,
      total: habits.length
    };
  });
}

export function weeklyData(habits: HabitWithEntries[], now: Date, daySwitchHour: number) {
  const today = startOfEffectiveDay(now, daySwitchHour);
  return Array.from({ length: 7 }, (_, index) => {
    const date = addDays(today, index - 6);
    return {
      date,
      label: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][date.getDay()],
      count: habits.reduce((sum, habit) => sum + completionCountOn(habit, date, daySwitchHour), 0)
    };
  });
}

export function totalWeeklyTarget(habits: HabitWithEntries[]): number {
  return habits.reduce((sum, habit) => sum + (habit.frequency === "Daily" ? Math.max(habit.dailyTarget, 1) * 7 : habit.targetPerWeek), 0);
}

export function appStats(habits: HabitWithEntries[], now: Date, daySwitchHour: number) {
  const weekly = weeklyData(habits, now, daySwitchHour);
  const weeklyTarget = totalWeeklyTarget(habits);
  const weeklyCompletions = weekly.reduce((sum, day) => sum + day.count, 0);
  const startOfThisWeek = startOfEffectiveWeek(now, daySwitchHour);
  const fourWeekRatios = Array.from({ length: 4 }, (_, index) => {
    const weekStart = addDays(startOfThisWeek, -7 * index);
    const weekEnd = addDays(weekStart, 6);
    const completions = habits.reduce((sum, habit) => sum + completionsBetween(habit, weekStart, weekEnd), 0);
    return weeklyTarget > 0 ? completions / weeklyTarget : 0;
  });
  let completedDays = 0;
  const today = startOfEffectiveDay(now, daySwitchHour);
  for (let offset = 0; offset < 30; offset += 1) {
    const date = addDays(today, -offset);
    if (habits.some((habit) => completionProgressOn(habit, date, daySwitchHour) >= 1)) completedDays += 1;
  }
  return {
    totalCompletions: habits.reduce((sum, habit) => sum + totalCompletions(habit), 0),
    averageCompletionRate: habits.length ? habits.reduce((sum, habit) => sum + completionRate(habit, now, daySwitchHour), 0) / habits.length : 0,
    bestStreak: habits.reduce((best, habit) => Math.max(best, longestStreak(habit, now, daySwitchHour)), 0),
    habitsCompletedToday: habits.filter((habit) => completionProgressOn(habit, now, daySwitchHour) >= 1).length,
    weeklyTarget,
    weeklyCompletions,
    weeklyGoalRatio: weeklyTarget > 0 ? Math.min(weeklyCompletions / weeklyTarget, 1) : 0,
    fourWeekAverage: fourWeekRatios.length ? Math.min(fourWeekRatios.reduce((sum, ratio) => sum + ratio, 0) / fourWeekRatios.length, 1) : 0,
    consistencyLast30Days: completedDays / 30,
    rankings: [...habits].sort((a, b) => completionRate(b, now, daySwitchHour) - completionRate(a, now, daySwitchHour)),
    weekly
  };
}

export function contributionGridForHabit(habit: HabitWithEntries, weeks: number, now: Date, daySwitchHour: number): ContributionCellData[][] {
  const today = startOfEffectiveDay(now, daySwitchHour);
  const weekStart = startOfEffectiveWeek(today, 0);
  const startDate = addDays(weekStart, -(weeks - 1) * 7);
  const dayIndex = indexEntriesByDay(habit.entries);
  return Array.from({ length: weeks }, (_, weekIndex) =>
    Array.from({ length: 7 }, (_, dayIndexInWeek) => {
      const date = addDays(startDate, weekIndex * 7 + dayIndexInWeek);
      const summary = completionSummaryForDay(habit, dayIndex, toStoredDay(date, daySwitchHour));
      return {
        date,
        count: summary.count,
        progress: summary.progress,
        completed: summary.progress >= 1,
        future: date.getTime() > today.getTime(),
        today: date.getTime() === today.getTime()
      };
    })
  );
}

export function overallContributionGrid(habits: HabitWithEntries[], weeks: number, now: Date, daySwitchHour: number): ContributionCellData[][] {
  const today = startOfEffectiveDay(now, daySwitchHour);
  const indexedHabits = habits.map((habit) => ({ habit, dayIndex: indexEntriesByDay(habit.entries) }));
  return Array.from({ length: weeks }, (_, weekOffset) =>
    Array.from({ length: 7 }, (_, dayOffset) => {
      const totalDaysBack = (weeks - 1 - weekOffset) * 7 + (6 - dayOffset);
      const date = addDays(today, -totalDaysBack);
      let progressSum = 0;
      for (const { habit, dayIndex } of indexedHabits) {
        progressSum += completionSummaryForDay(habit, dayIndex, toStoredDay(date, daySwitchHour)).progress;
      }
      const progress = indexedHabits.length ? progressSum / indexedHabits.length : 0;
      return { date, count: Math.round(progress * habits.length), progress, completed: progress >= 1, future: false, today: date.getTime() === today.getTime() };
    })
  );
}

export function actualStrengthHistory(habit: HabitWithEntries, now: Date, daySwitchHour: number): BehaviorPoint[] {
  const creationDay = startOfEffectiveDay(new Date(habit.createdAt), daySwitchHour);
  const today = startOfEffectiveDay(now, daySwitchHour);
  const totalDays = Math.max(differenceInLocalDays(creationDay, today), 0);
  const dailyCounts = new Map<number, number>();
  habit.entries.forEach((entry) => {
    const index = differenceInLocalDays(creationDay, new Date(entry.date));
    if (index >= 0) dailyCounts.set(index, Math.max(dailyCounts.get(index) ?? 0, entry.count));
  });

  const points: BehaviorPoint[] = [];
  let strength = 0;
  if (habit.frequency === "Daily") {
    for (let day = 0; day <= totalDays; day += 1) {
      const count = dailyCounts.get(day) ?? 0;
      if (count >= Math.max(habit.dailyTarget, 1)) {
        strength = Math.min(strength + 0.045 * (1 - strength), 1);
      } else if (day > 0) {
        strength = Math.max(strength - 0.08 * (1 - strength * 0.7), 0);
      }
      points.push({ day, strength, kind: "actual" });
    }
    return points;
  }

  let currentWeek = 0;
  let completionsThisWeekCount = 0;
  let weekStartDay = 0;
  const weeklyTarget = Math.max(1, positiveWeeklyTarget(habit));
  for (let day = 0; day <= totalDays; day += 1) {
    const weekIndex = Math.floor(day / 7);
    if (weekIndex > currentWeek) {
      if (completionsThisWeekCount >= weeklyTarget) {
        strength = Math.min(strength + 0.12 * (1 - strength), 1);
      } else if (currentWeek > 0) {
        const completionRatio = completionsThisWeekCount / weeklyTarget;
        strength = Math.max(strength - 0.15 * (1 - completionRatio) * (1 - strength * 0.5), 0);
      }
      for (let d = weekStartDay; d < day; d += 1) points.push({ day: d, strength, kind: "actual" });
      currentWeek = weekIndex;
      completionsThisWeekCount = 0;
      weekStartDay = day;
    }
    completionsThisWeekCount += dailyCounts.get(day) ?? 0;
  }
  const currentWeekBonus = Math.min(completionsThisWeekCount / weeklyTarget, 1) * 0.12 * (1 - strength) * 0.5;
  for (let d = weekStartDay; d <= totalDays; d += 1) points.push({ day: d, strength: Math.min(strength + currentWeekBonus, 1), kind: "actual" });
  return points;
}

export function idealStrength(day: number): number {
  if (day >= 66) return 1;
  const k = -Math.log(1 - 0.95) / 66;
  return Math.min(Math.max(1 - Math.exp(-k * day), 0), 1);
}

export function behaviorCurve(habit: HabitWithEntries, now: Date, daySwitchHour: number): BehaviorPoint[] {
  const actual = actualStrengthHistory(habit, now, daySwitchHour);
  const createdDay = startOfEffectiveDay(new Date(habit.createdAt), daySwitchHour);
  const today = startOfEffectiveDay(now, daySwitchHour);
  const daysSinceCreated = Math.max(differenceInLocalDays(createdDay, today), 0);
  const startDay = Math.max(0, daysSinceCreated - 100);
  const endDay = Math.max(startDay + 100, daysSinceCreated + 14);
  const visibleActual = actual.filter((point) => point.day >= startDay);
  const ideal = Array.from({ length: endDay - startDay + 1 }, (_, offset) => ({ day: startDay + offset, strength: idealStrength(offset), kind: "ideal" as const }));
  const currentStrength = actual.at(-1)?.strength ?? 0;
  let strength = currentStrength;
  const projected: BehaviorPoint[] = [];
  if (habit.frequency === "Daily") {
    const rate = completionRate(habit, now, daySwitchHour) / 100;
    for (let day = daysSinceCreated; day <= endDay; day += 1) {
      strength = Math.min(Math.max(strength + rate * 0.045 * (1 - strength) - (1 - rate) * 0.08 * (1 - strength * 0.7), 0), 1);
      projected.push({ day, strength, kind: "projected" });
    }
  } else {
    const weeklyTarget = Math.max(1, positiveWeeklyTarget(habit));
    const avgCompletionsPerWeek = habit.entries.length === 0 ? 0 : totalCompletions(habit) / Math.max(1, daysSinceCreated / 7);
    const weeklySuccessRate = Math.min(avgCompletionsPerWeek / weeklyTarget, 1);
    let currentWeekInProjection = Math.floor(daysSinceCreated / 7);
    for (let day = daysSinceCreated; day <= endDay; day += 1) {
      const weekIndex = Math.floor(day / 7);
      if (weekIndex > currentWeekInProjection) {
        const expectedGain = weeklySuccessRate * 0.12 * (1 - strength);
        const expectedDecay = (1 - weeklySuccessRate) * 0.15 * (1 - strength * 0.5);
        strength = Math.min(Math.max(strength + expectedGain - expectedDecay, 0), 1);
        currentWeekInProjection = weekIndex;
      }
      projected.push({ day, strength, kind: "projected" });
    }
  }
  return [...ideal, ...visibleActual, ...projected];
}

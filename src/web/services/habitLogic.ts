import type { HabitEntry, HabitWithEntries } from "../models/habit";
import {
  addDays,
  differenceInLocalDays,
  localDateKey,
  parseLocalDateKey,
  startOfEffectiveDay,
  startOfEffectiveWeek,
  startOfLocalDay,
  toStoredDay
} from "../utils/date";

export function normalizedCount(entry: HabitEntry): number {
  return entry.count > 0 ? entry.count : entry.completed ? 1 : 0;
}

export function positiveWeeklyTarget(habit: HabitWithEntries): number {
  return Number.isFinite(habit.targetPerWeek) && habit.targetPerWeek > 0 ? Math.floor(habit.targetPerWeek) : 0;
}

export function entryIsCompleted(habit: HabitWithEntries, entry: HabitEntry): boolean {
  const count = normalizedCount(entry);
  return habit.frequency === "Daily" ? count >= Math.max(habit.dailyTarget, 1) : count > 0;
}

export type HabitDayIndex = Map<string, HabitEntry>;

export function indexEntriesByDay(entries: HabitEntry[]): HabitDayIndex {
  const index: HabitDayIndex = new Map();
  for (const entry of entries) {
    const key = localDateKey(startOfLocalDay(new Date(entry.date)));
    if (!index.has(key)) index.set(key, entry);
  }
  return index;
}

export function completionSummaryForDay(habit: HabitWithEntries, index: HabitDayIndex, dayKey: string) {
  const entry = index.get(dayKey);
  const count = entry ? normalizedCount(entry) : 0;
  const completed = entry ? entryIsCompleted(habit, entry) : false;
  const progress = habit.frequency === "Daily" ? Math.min(count / Math.max(habit.dailyTarget, 1), 1) : completed ? 1 : 0;
  return { count, completed, progress };
}

function entryForDay(habit: HabitWithEntries, dayKey: string): HabitEntry | undefined {
  return habit.entries.find((entry) => localDateKey(startOfLocalDay(new Date(entry.date))) === dayKey);
}

export function completionCountOn(habit: HabitWithEntries, date: Date, daySwitchHour: number): number {
  const entry = entryForDay(habit, toStoredDay(date, daySwitchHour));
  return entry ? normalizedCount(entry) : 0;
}

export function isCompletedOn(habit: HabitWithEntries, date: Date, daySwitchHour: number): boolean {
  const entry = entryForDay(habit, toStoredDay(date, daySwitchHour));
  return entry ? entryIsCompleted(habit, entry) : false;
}

export function completionProgressOn(habit: HabitWithEntries, date: Date, daySwitchHour: number): number {
  if (habit.frequency === "Daily") {
    return Math.min(completionCountOn(habit, date, daySwitchHour) / Math.max(habit.dailyTarget, 1), 1);
  }
  return isCompletedOn(habit, date, daySwitchHour) ? 1 : 0;
}

export function totalCompletions(habit: HabitWithEntries): number {
  return habit.entries.reduce((sum, entry) => sum + normalizedCount(entry), 0);
}

export function completionsBetween(habit: HabitWithEntries, start: Date, end: Date): number {
  const startMs = startOfLocalDay(start).getTime();
  const endMs = startOfLocalDay(end).getTime();
  return habit.entries
    .filter((entry) => {
      const entryMs = startOfLocalDay(new Date(entry.date)).getTime();
      return entryMs >= startMs && entryMs <= endMs;
    })
    .reduce((sum, entry) => sum + normalizedCount(entry), 0);
}

export function completionsThisWeek(habit: HabitWithEntries, now: Date, daySwitchHour: number): number {
  const today = startOfEffectiveDay(now, daySwitchHour);
  const weekStart = startOfEffectiveWeek(now, daySwitchHour);
  return completionsBetween(habit, weekStart, today);
}

export function isWeeklyGoalMet(habit: HabitWithEntries, now: Date, daySwitchHour: number): boolean {
  const target = positiveWeeklyTarget(habit);
  return target > 0 && completionsThisWeek(habit, now, daySwitchHour) >= target;
}

export function weeklyProgress(habit: HabitWithEntries, now: Date, daySwitchHour: number): number {
  const target = positiveWeeklyTarget(habit);
  if (target <= 0) return 0;
  return Math.min(completionsThisWeek(habit, now, daySwitchHour) / target, 1);
}

function weeklyCompletionTotals(habit: HabitWithEntries): Map<string, number> {
  const totals = new Map<string, number>();
  for (const entry of habit.entries) {
    const weekKey = localDateKey(startOfEffectiveWeek(new Date(entry.date), 0));
    totals.set(weekKey, (totals.get(weekKey) ?? 0) + normalizedCount(entry));
  }
  return totals;
}

export function currentStreak(habit: HabitWithEntries, now: Date, daySwitchHour: number): number {
  if (habit.frequency === "Daily") {
    const completed = new Set(
      habit.entries
        .filter((entry) => entryIsCompleted(habit, entry))
        .map((entry) => localDateKey(startOfLocalDay(new Date(entry.date))))
    );
    let streak = 0;
    let current = startOfEffectiveDay(now, daySwitchHour);
    while (completed.has(localDateKey(current))) {
      streak += 1;
      current = addDays(current, -1);
    }
    return streak;
  }

  const target = positiveWeeklyTarget(habit);
  if (target <= 0) return 0;
  const totals = weeklyCompletionTotals(habit);
  let streak = 0;
  let weekStart = startOfEffectiveWeek(now, daySwitchHour);
  while ((totals.get(localDateKey(weekStart)) ?? 0) >= target) {
    streak += 1;
    weekStart = addDays(weekStart, -7);
  }
  return streak;
}

export function longestStreak(habit: HabitWithEntries, now: Date, daySwitchHour: number): number {
  if (habit.frequency === "Daily") {
    const sortedKeys = Array.from(
      new Set(
        habit.entries
          .filter((entry) => entryIsCompleted(habit, entry))
          .map((entry) => localDateKey(startOfLocalDay(new Date(entry.date))))
      )
    ).sort();
    if (sortedKeys.length === 0) return 0;
    let longest = 1;
    let current = 1;
    for (let index = 1; index < sortedKeys.length; index += 1) {
      const diff = differenceInLocalDays(parseLocalDateKey(sortedKeys[index - 1]), parseLocalDateKey(sortedKeys[index]));
      if (diff === 1) {
        current += 1;
        longest = Math.max(longest, current);
      } else if (diff > 1) {
        current = 1;
      }
    }
    return longest;
  }

  const target = positiveWeeklyTarget(habit);
  if (target <= 0) return 0;
  const completedEntries = habit.entries.filter((entry) => entryIsCompleted(habit, entry));
  if (completedEntries.length === 0) return 0;
  const first = completedEntries.map((entry) => new Date(entry.date)).sort((a, b) => a.getTime() - b.getTime())[0];
  let weekStart = startOfEffectiveWeek(first, 0);
  const today = startOfEffectiveDay(now, daySwitchHour);
  const totals = weeklyCompletionTotals(habit);
  let longest = 0;
  let current = 0;
  while (weekStart <= today) {
    if ((totals.get(localDateKey(weekStart)) ?? 0) >= target) {
      current += 1;
      longest = Math.max(longest, current);
    } else {
      current = 0;
    }
    weekStart = addDays(weekStart, 7);
  }
  return longest;
}

export function completionRate(habit: HabitWithEntries, now: Date, daySwitchHour: number): number {
  const createdDay = startOfEffectiveDay(new Date(habit.createdAt), daySwitchHour);
  const today = startOfEffectiveDay(now, daySwitchHour);
  const daysSinceCreation = Math.max(0, differenceInLocalDays(createdDay, today));
  if (habit.frequency === "Daily") {
    const totalDays = daysSinceCreation + 1;
    const expectedTotal = totalDays * Math.max(habit.dailyTarget, 1);
    return Math.min((totalCompletions(habit) / expectedTotal) * 100, 100);
  }

  const target = positiveWeeklyTarget(habit);
  if (target <= 0) return 0;
  const weeksSinceCreation = Math.floor(daysSinceCreation / 7);
  if (weeksSinceCreation <= 0) {
    const createdThisWeekCompletions = completionsThisWeek(habit, now, daySwitchHour);
    return Math.min((createdThisWeekCompletions / target) * 100, 100);
  }
  return Math.min((totalCompletions(habit) / ((weeksSinceCreation + 1) * target)) * 100, 100);
}

export interface ToggleResult {
  entry: HabitEntry;
  shouldCreate: boolean;
}

export function toggleCompletion(habit: HabitWithEntries, date: Date, daySwitchHour: number): ToggleResult {
  const key = toStoredDay(date, daySwitchHour);
  const existing = entryForDay(habit, key);
  if (existing) {
    const currentCount = normalizedCount(existing);
    if (habit.frequency === "Daily") {
      if (currentCount >= Math.max(habit.dailyTarget, 1)) {
        return { entry: { ...existing, count: 0, completed: false }, shouldCreate: false };
      }
      const nextCount = Math.min(currentCount + 1, Math.max(habit.dailyTarget, 1));
      return { entry: { ...existing, count: nextCount, completed: nextCount >= Math.max(habit.dailyTarget, 1) }, shouldCreate: false };
    }
    const completed = !(currentCount > 0);
    return { entry: { ...existing, completed, count: completed ? 1 : 0 }, shouldCreate: false };
  }

  const count = 1;
  return {
    entry: {
      id: crypto.randomUUID(),
      habitId: habit.id,
      date: parseLocalDateKey(key).toISOString(),
      completed: habit.frequency === "Daily" ? count >= Math.max(habit.dailyTarget, 1) : true,
      count
    },
    shouldCreate: true
  };
}

export function frequencyLabel(habit: HabitWithEntries): string {
  if (habit.frequency === "Daily") return habit.dailyTarget === 1 ? "Daily" : `${habit.dailyTarget}x per day`;
  return `${habit.targetPerWeek}x per week`;
}

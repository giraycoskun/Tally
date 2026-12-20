import type { HabitWithEntries } from "../models/habit";
import { isCompletedOn } from "./habitLogic";

export type ReminderCapability = "available" | "denied" | "unsupported";

export function getReminderCapability(): ReminderCapability {
  if (!("Notification" in window)) return "unsupported";
  if (Notification.permission === "denied") return "denied";
  return "available";
}

export async function requestReminderPermission(): Promise<ReminderCapability> {
  if (!("Notification" in window)) return "unsupported";
  const permission = await Notification.requestPermission();
  return permission === "denied" ? "denied" : "available";
}

export function describeReminderLimits(): string {
  if (!("Notification" in window)) {
    return "This browser does not support notifications. Tally will keep reminder settings, but cannot show alerts here.";
  }
  if (Notification.permission === "denied") {
    return "Notifications are blocked in this browser. Tally keeps reminder settings so they can work if permission is restored.";
  }
  return "Browsers do not provide iOS-style durable local notification scheduling for every PWA. Tally stores your reminder plan and can show notifications while the app is active.";
}

export function reminderText(habit: HabitWithEntries): string {
  if (!habit.reminderEnabled) return "Reminders Off";
  if (habit.reminderType === "Single") {
    const formatter = new Intl.DateTimeFormat(undefined, { hour: "numeric", minute: "2-digit" });
    const times = habit.reminderTimes.map((time) => formatter.format(new Date(time))).join(", ");
    return times ? `Daily at ${times}` : "No times set";
  }
  const formatter = new Intl.DateTimeFormat(undefined, { hour: "numeric", minute: "2-digit" });
  return `Every ${habit.periodicIntervalHours} hour${habit.periodicIntervalHours > 1 ? "s" : ""}, ${formatter.format(new Date(habit.periodicStartTime ?? ""))}-${formatter.format(new Date(habit.periodicEndTime ?? ""))}`;
}

export function smartReminderBody(habit: HabitWithEntries, now: Date, daySwitchHour: number, streak: number, rate: number): string {
  if (isCompletedOn(habit, now, daySwitchHour)) return `Great job completing ${habit.name} today.`;
  if (streak >= 7) return `${streak} day streak. Keep the momentum going.`;
  if (streak >= 3) return `Great progress. You're on a ${streak} day streak.`;
  if (streak === 0 && rate > 50) return "Start a new streak today. You've been doing great overall.";
  if (rate < 30) return "Small steps lead to big changes. Let's do this.";
  return "Don't break the chain. Complete your habit today.";
}

export type HabitFrequency = "Daily" | "Weekly";
export type ReminderType = "Single" | "Periodic";
export type ThemeName = "Purple" | "Blue" | "Green" | "Orange" | "Teal";

export interface Habit {
  id: string;
  name: string;
  icon: string;
  colorHex: string;
  createdAt: string;
  reminderTime?: string | null;
  reminderTimes: string[];
  reminderEnabled: boolean;
  frequency: HabitFrequency;
  targetPerWeek: number;
  dailyTarget: number;
  sortOrder: number;
  reminderType: ReminderType;
  periodicStartTime?: string | null;
  periodicEndTime?: string | null;
  periodicIntervalHours: number;
  updatedAt?: string;
}

export interface HabitEntry {
  id: string;
  habitId: string;
  date: string;
  completed: boolean;
  count: number;
  updatedAt?: string;
}

export interface HabitWithEntries extends Habit {
  entries: HabitEntry[];
}

export interface AppSettings {
  id: "settings";
  selectedTheme: ThemeName;
  daySwitchHour: number;
  notificationsEnabled: boolean;
}

export interface DeviceProfile {
  id: "device";
  deviceId: string;
  name: string;
  createdAt: string;
}

export interface SyncTombstone {
  key: string;
  entity: "habit" | "entry";
  recordId: string;
  updatedAt: string;
}

export interface SyncStateRecord {
  id: "state";
  userId: string;
  cursor: number;
  habits: Record<string, string>;
  entries: Record<string, string>;
  lastSyncedAt: string | null;
}

export interface SyncAccount {
  id: "sync";
  username: string;
  userId: string;
  sessionId: string;
  sessionToken: string;
  expiresAt: string;
  connectedAt: string;
}

export const defaultSettings: AppSettings = {
  id: "settings",
  selectedTheme: "Purple",
  daySwitchHour: 0,
  notificationsEnabled: true
};

export const habitIcons = [
  "checkmark.circle",
  "star.fill",
  "heart.fill",
  "book.fill",
  "figure.run",
  "drop.fill",
  "moon.fill",
  "sun.max.fill",
  "brain.head.profile",
  "dumbbell.fill",
  "fork.knife",
  "cup.and.saucer.fill",
  "bed.double.fill",
  "pencil",
  "music.note",
  "gamecontroller.fill",
  "leaf.fill",
  "pills.fill",
  "cross.case.fill",
  "creditcard.fill",
  "figure.cooldown",
  "drop.triangle"
] as const;

export const habitColors = [
  "#4CAF50",
  "#2196F3",
  "#9C27B0",
  "#FF9800",
  "#F44336",
  "#00BCD4",
  "#E91E63",
  "#795548",
  "#607D8B",
  "#3F51B5",
  "#009688",
  "#FFC107"
] as const;

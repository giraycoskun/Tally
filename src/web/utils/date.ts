const dayMs = 24 * 60 * 60 * 1000;

export function startOfLocalDay(date: Date): Date {
  return new Date(date.getFullYear(), date.getMonth(), date.getDate());
}

export function addDays(date: Date, days: number): Date {
  const next = new Date(date);
  next.setDate(next.getDate() + days);
  return next;
}

export function differenceInLocalDays(from: Date, to: Date): number {
  const a = startOfLocalDay(from).getTime();
  const b = startOfLocalDay(to).getTime();
  return Math.round((b - a) / dayMs);
}

export function effectiveDate(date: Date, daySwitchHour: number): Date {
  if (date.getHours() === 0 && date.getMinutes() === 0 && date.getSeconds() === 0) {
    return date;
  }
  if (daySwitchHour > 0 && date.getHours() < daySwitchHour) {
    return addDays(date, -1);
  }
  return date;
}

export function startOfEffectiveDay(date: Date, daySwitchHour: number): Date {
  return startOfLocalDay(effectiveDate(date, daySwitchHour));
}

export function localDateKey(date: Date): string {
  const y = date.getFullYear();
  const m = `${date.getMonth() + 1}`.padStart(2, "0");
  const d = `${date.getDate()}`.padStart(2, "0");
  return `${y}-${m}-${d}`;
}

export function parseLocalDateKey(key: string): Date {
  const [year, month, day] = key.split("-").map(Number);
  return new Date(year, month - 1, day);
}

export function toStoredDay(date: Date, daySwitchHour: number): string {
  return localDateKey(startOfEffectiveDay(date, daySwitchHour));
}

export function isSameEffectiveDay(a: Date, b: Date, daySwitchHour: number): boolean {
  return localDateKey(startOfEffectiveDay(a, daySwitchHour)) === localDateKey(startOfEffectiveDay(b, daySwitchHour));
}

export function startOfEffectiveWeek(date: Date, daySwitchHour: number): Date {
  const effective = startOfEffectiveDay(date, daySwitchHour);
  const firstWeekday = 0;
  const shift = (effective.getDay() - firstWeekday + 7) % 7;
  return addDays(effective, -shift);
}

export function combineDateWithTime(date: Date, time: string): Date {
  const [hours, minutes] = time.split(":").map(Number);
  return new Date(date.getFullYear(), date.getMonth(), date.getDate(), hours, minutes, 0);
}

export function dateToTimeValue(value?: string | null): string {
  if (!value) return "09:00";
  const date = new Date(value);
  return `${date.getHours().toString().padStart(2, "0")}:${date.getMinutes().toString().padStart(2, "0")}`;
}

export function timeValueToIso(time: string): string {
  return combineDateWithTime(new Date(2001, 0, 1), time).toISOString();
}

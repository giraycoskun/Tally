import { useMemo, useState } from "react";
import type { HabitWithEntries } from "../models/habit";
import { habitColors, habitIcons } from "../models/habit";
import { dateToTimeValue } from "../utils/date";
import { SymbolIcon } from "./SymbolIcon";
import type { HabitFormValues } from "../services/repository";

const defaultValues: HabitFormValues = {
  name: "",
  icon: "checkmark.circle",
  colorHex: "#4CAF50",
  frequency: "Daily",
  targetPerWeek: 3,
  dailyTarget: 1,
  reminderEnabled: false,
  reminderType: "Single",
  reminderTimes: ["09:00"],
  periodicStartTime: "08:00",
  periodicEndTime: "22:00",
  periodicIntervalHours: 2
};

function valuesFromHabit(habit?: HabitWithEntries): HabitFormValues {
  if (!habit) return defaultValues;
  return {
    name: habit.name,
    icon: habit.icon,
    colorHex: habit.colorHex,
    frequency: habit.frequency,
    targetPerWeek: habit.targetPerWeek,
    dailyTarget: habit.dailyTarget,
    reminderEnabled: habit.reminderEnabled,
    reminderType: habit.reminderType,
    reminderTimes: habit.reminderTimes.length ? habit.reminderTimes.map(dateToTimeValue) : ["09:00"],
    periodicStartTime: dateToTimeValue(habit.periodicStartTime),
    periodicEndTime: dateToTimeValue(habit.periodicEndTime),
    periodicIntervalHours: habit.periodicIntervalHours
  };
}

export function HabitForm({ habit, onCancel, onSubmit }: { habit?: HabitWithEntries; onCancel: () => void; onSubmit: (values: HabitFormValues) => Promise<void> }) {
  const [values, setValues] = useState<HabitFormValues>(() => valuesFromHabit(habit));
  const canSave = values.name.trim().length > 0;
  const label = useMemo(() => (values.frequency === "Daily" ? (values.dailyTarget === 1 ? "Daily" : `${values.dailyTarget}x per day`) : `${values.targetPerWeek}x per week`), [values]);

  return (
    <form
      className="sheet-form"
      onSubmit={(event) => {
        event.preventDefault();
        if (canSave) void onSubmit(values);
      }}
    >
      <div className="sheet-header">
        <button type="button" className="text-button" onClick={onCancel}>
          Cancel
        </button>
        <h2>{habit ? "Edit Habit" : "New Habit"}</h2>
        <button type="submit" className="text-button" disabled={!canSave}>
          Save
        </button>
      </div>

      <label className="field">
        <span>Habit name</span>
        <input value={values.name} onChange={(e) => setValues({ ...values, name: e.target.value })} autoFocus />
      </label>

      <fieldset>
        <legend>Icon</legend>
        <div className="choice-grid icons">
          {habitIcons.map((icon) => (
            <button className={values.icon === icon ? "choice active" : "choice"} type="button" key={icon} onClick={() => setValues({ ...values, icon })} aria-label={icon}>
              <SymbolIcon name={icon} />
            </button>
          ))}
        </div>
      </fieldset>

      <fieldset>
        <legend>Color</legend>
        <div className="choice-grid colors">
          {habitColors.map((colorHex) => (
            <button className={values.colorHex === colorHex ? "swatch active" : "swatch"} type="button" key={colorHex} onClick={() => setValues({ ...values, colorHex })} aria-label={colorHex} style={{ backgroundColor: colorHex }} />
          ))}
        </div>
      </fieldset>

      <fieldset>
        <legend>Frequency</legend>
        <div className="segmented">
          {(["Daily", "Weekly"] as const).map((frequency) => (
            <button type="button" className={values.frequency === frequency ? "active" : ""} key={frequency} onClick={() => setValues({ ...values, frequency })}>
              {frequency}
            </button>
          ))}
        </div>
        {values.frequency === "Daily" ? (
          <label className="field inline">
            <span>{values.dailyTarget} time{values.dailyTarget > 1 ? "s" : ""} per day</span>
            <input type="range" min={1} max={12} value={values.dailyTarget} onChange={(e) => setValues({ ...values, dailyTarget: Number(e.target.value) })} />
          </label>
        ) : (
          <label className="field inline">
            <span>{values.targetPerWeek} times per week</span>
            <input type="range" min={1} max={6} value={values.targetPerWeek} onChange={(e) => setValues({ ...values, targetPerWeek: Number(e.target.value) })} />
          </label>
        )}
      </fieldset>

      <fieldset>
        <legend>Reminders</legend>
        <label className="toggle-row">
          <span>Enable Reminders</span>
          <input type="checkbox" checked={values.reminderEnabled} onChange={(e) => setValues({ ...values, reminderEnabled: e.target.checked })} />
        </label>
        {values.reminderEnabled ? (
          <>
            <div className="segmented">
              <button type="button" className={values.reminderType === "Single" ? "active" : ""} onClick={() => setValues({ ...values, reminderType: "Single" })}>
                Once a day
              </button>
              <button type="button" className={values.reminderType === "Periodic" ? "active" : ""} onClick={() => setValues({ ...values, reminderType: "Periodic" })}>
                Regular intervals
              </button>
            </div>
            {values.reminderType === "Single" ? (
              <div className="time-list">
                {values.reminderTimes.map((time, index) => (
                  <label className="field inline" key={`${time}-${index}`}>
                    <span>Time {index + 1}</span>
                    <input type="time" value={time} onChange={(e) => setValues({ ...values, reminderTimes: values.reminderTimes.map((item, i) => (i === index ? e.target.value : item)) })} />
                    {values.reminderTimes.length > 1 ? (
                      <button type="button" className="icon-button danger" onClick={() => setValues({ ...values, reminderTimes: values.reminderTimes.filter((_, i) => i !== index) })}>
                        -
                      </button>
                    ) : null}
                  </label>
                ))}
                <button type="button" className="secondary-button" onClick={() => setValues({ ...values, reminderTimes: [...values.reminderTimes, "09:00"] })}>
                  Add Time
                </button>
              </div>
            ) : (
              <div className="time-list">
                <label className="field inline">
                  <span>From</span>
                  <input type="time" value={values.periodicStartTime} onChange={(e) => setValues({ ...values, periodicStartTime: e.target.value })} />
                </label>
                <label className="field inline">
                  <span>To</span>
                  <input type="time" value={values.periodicEndTime} onChange={(e) => setValues({ ...values, periodicEndTime: e.target.value })} />
                </label>
                <label className="field inline">
                  <span>Every {values.periodicIntervalHours} hour{values.periodicIntervalHours > 1 ? "s" : ""}</span>
                  <input type="range" min={1} max={6} value={values.periodicIntervalHours} onChange={(e) => setValues({ ...values, periodicIntervalHours: Number(e.target.value) })} />
                </label>
              </div>
            )}
          </>
        ) : null}
      </fieldset>

      <div className="preview-row">
        <span className="habit-symbol" style={{ color: values.colorHex, backgroundColor: `${values.colorHex}22` }}>
          <SymbolIcon name={values.icon} />
        </span>
        <div>
          <strong>{values.name.trim() || "Habit Name"}</strong>
          <span>{label}</span>
        </div>
      </div>
    </form>
  );
}

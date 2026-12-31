//
//  WidgetSnapshot.swift
//  Tally
//
//  Compact projection of Tally's SwiftData store for the Today widget.
//  The app writes it to the shared App Group; the widget evaluates it against
//  the current time so the display rolls over at the configured day boundary
//  even if Tally has not been opened again. Widget taps update the snapshot
//  immediately and queue a pending toggle that the app replays into SwiftData.
//

import Foundation
import SwiftUI

enum TallyWidgetConstants {
    static let kind = "TallyTodayWidget"
    static let appGroupIdentifier = "group.giraycoskun.dev.Tally"
    static let snapshotFileName = "widget-snapshot.json"
}

enum TallyWidgetHabitFrequency: String, Codable, Equatable {
    case daily
    case weekly
}

struct TallyWidgetHabitSnapshot: Codable, Equatable, Identifiable {
    let id: UUID
    let name: String
    let icon: String
    let colorHex: String
    let frequency: TallyWidgetHabitFrequency
    let targetPerWeek: Int
    let dailyTarget: Int
    /// One normalized completion count per day in `TallyWidgetSnapshot.windowDayKeys`.
    let dailyCounts: [Int]
}

struct TallyWidgetPendingToggle: Codable, Equatable, Identifiable {
    let id: UUID
    let habitID: UUID
    let dayKey: String
    let createdAt: Date
}

struct TallyWidgetSnapshot: Codable, Equatable {
    static let currentVersion = 1
    static let historyLength = 49
    static let weekStripLength = 7

    let version: Int
    let generatedAt: Date
    let effectiveDayKey: String
    let daySwitchHour: Int
    let themeRaw: String
    let windowDayKeys: [String]
    let habits: [TallyWidgetHabitSnapshot]
    /// Widget taps waiting for the app to replay them into SwiftData. Absent in app-written snapshots.
    var pendingToggles: [TallyWidgetPendingToggle]? = nil
}

struct TallyWidgetWeekDay: Equatable, Identifiable {
    let key: String
    let date: Date
    let completed: Int
    let total: Int
    let isToday: Bool
    var isFuture: Bool = false
    var weeklyCompleted: Int = 0
    var weeklyTotal: Int = 0

    var id: String { key }

    var ratio: Double {
        guard total > 0 else { return 0 }
        return min(Double(completed) / Double(total), 1)
    }

    var accessibilityText: String {
        let weekday = date.formatted(.dateTime.weekday(.wide))
        return "\(weekday): \(completed) of \(total) habits"
    }
}

struct TallyWidgetHabitData: Equatable, Identifiable {
    let id: UUID
    let name: String
    let icon: String
    let colorHex: String
    let frequency: TallyWidgetHabitFrequency
    let dailyTarget: Int
    let weeklyTarget: Int
    let todayCount: Int
    let weekCount: Int
    let isCompletedToday: Bool
    let isGoalMet: Bool
    let dailyProgress: Double
    let detailText: String

    /// Progress toward a weekly habit's target in the current effective week.
    var weeklyProgress: Double {
        guard frequency == .weekly else { return 0 }
        return min(Double(max(weekCount, 0)) / Double(max(weeklyTarget, 1)), 1)
    }
}

struct TallyWidgetData: Equatable {
    let theme: ThemeColor
    let date: Date
    let effectiveDayKey: String
    let daySwitchHour: Int
    let totalHabits: Int
    let completedHabits: Int
    let weekDays: [TallyWidgetWeekDay]
    /// Last seven days using only weekly habits, for the This week section strip.
    let weeklyWeekDays: [TallyWidgetWeekDay]
    /// Seven week columns (oldest to newest), each with Sunday through Saturday rows.
    let activityWeeks: [[TallyWidgetWeekDay]]
    let habits: [TallyWidgetHabitData]

    /// First habit still waiting to be completed today, in the habit's sort order.
    var nextIncompleteHabit: TallyWidgetHabitData? {
        habits.first(where: { !$0.isCompletedToday })
    }

    /// Overall completion for the Today section ring.
    var todayProgress: Double {
        guard totalHabits > 0 else { return 0 }
        return min(Double(completedHabits) / Double(totalHabits), 1)
    }

    var dailyHabits: [TallyWidgetHabitData] {
        habits.filter { $0.frequency == .daily }
    }

    var weeklyHabits: [TallyWidgetHabitData] {
        habits.filter { $0.frequency == .weekly }
    }

    var hasWeeklyGoals: Bool {
        !weeklyHabits.isEmpty
    }

    /// Weekly completions counted toward weekly goals in the current effective week.
    var weeklyCompletedUnits: Int {
        weeklyHabits.reduce(0) { total, habit in
            total + min(max(habit.weekCount, 0), habit.weeklyTarget)
        }
    }

    var weeklyTargetUnits: Int {
        weeklyHabits.reduce(0) { total, habit in
            total + habit.weeklyTarget
        }
    }

    /// Aggregate progress toward all weekly goals for the This week section ring.
    var weeklyProgress: Double {
        guard weeklyTargetUnits > 0 else { return 0 }
        return min(Double(weeklyCompletedUnits) / Double(weeklyTargetUnits), 1)
    }

    var weeklyGoalsMet: Int {
        weeklyHabits.filter(\.isGoalMet).count
    }
}

enum TallyWidgetDayKey {
    static func key(for date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }

    static func date(from key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

extension TallyWidgetSnapshot {
    /// Applies Tally's toggle semantics to one habit for the display day, shifts a stale
    /// seven-week window to the current day when needed, and queues the same operation for
    /// the app to replay into SwiftData. Returns nil when the habit is not in the snapshot.
    func toggling(
        habitID: UUID,
        at now: Date,
        operationID: UUID = UUID(),
        calendar: Calendar = .current
    ) -> TallyWidgetSnapshot? {
        let dateService = DateService.shared
        let actualDay = dateService.startOfEffectiveDay(for: now, daySwitchHour: daySwitchHour)
        let actualKey = TallyWidgetDayKey.key(for: actualDay, calendar: calendar)
        let displayKey = max(actualKey, effectiveDayKey)
        let displayDate = TallyWidgetDayKey.date(from: displayKey, calendar: calendar) ?? actualDay

        let windowKeys: [String]
        var updatedHabits = habits
        if windowDayKeys.last == displayKey, windowDayKeys.count == Self.historyLength {
            windowKeys = windowDayKeys
        } else {
            let newKeys = (0..<Self.historyLength).compactMap { index -> String? in
                guard let day = calendar.date(
                    byAdding: .day,
                    value: index - (Self.historyLength - 1),
                    to: displayDate
                ) else { return nil }
                return TallyWidgetDayKey.key(for: day, calendar: calendar)
            }
            var oldIndexByKey: [String: Int] = [:]
            for (index, key) in windowDayKeys.enumerated() {
                oldIndexByKey[key] = index
            }
            updatedHabits = habits.map { habit in
                let counts = newKeys.map { key -> Int in
                    guard let oldIndex = oldIndexByKey[key],
                          habit.dailyCounts.indices.contains(oldIndex) else {
                        return 0
                    }
                    return max(habit.dailyCounts[oldIndex], 0)
                }
                return TallyWidgetHabitSnapshot(
                    id: habit.id,
                    name: habit.name,
                    icon: habit.icon,
                    colorHex: habit.colorHex,
                    frequency: habit.frequency,
                    targetPerWeek: habit.targetPerWeek,
                    dailyTarget: habit.dailyTarget,
                    dailyCounts: counts
                )
            }
            windowKeys = newKeys
        }

        guard let habitIndex = updatedHabits.firstIndex(where: { $0.id == habitID }),
              let dayIndex = windowKeys.firstIndex(of: displayKey) else {
            return nil
        }
        let habit = updatedHabits[habitIndex]
        var counts = habit.dailyCounts
        if counts.count != windowKeys.count {
            var padded = Array(repeating: 0, count: windowKeys.count)
            for index in 0..<min(counts.count, padded.count) {
                padded[index] = max(counts[index], 0)
            }
            counts = padded
        }
        let current = counts[dayIndex]
        let nextCount: Int
        switch habit.frequency {
        case .daily:
            let target = max(habit.dailyTarget, 1)
            nextCount = current >= target ? 0 : min(current + 1, target)
        case .weekly:
            nextCount = current > 0 ? 0 : 1
        }
        counts[dayIndex] = nextCount
        updatedHabits[habitIndex] = TallyWidgetHabitSnapshot(
            id: habit.id,
            name: habit.name,
            icon: habit.icon,
            colorHex: habit.colorHex,
            frequency: habit.frequency,
            targetPerWeek: habit.targetPerWeek,
            dailyTarget: habit.dailyTarget,
            dailyCounts: counts
        )

        let operation = TallyWidgetPendingToggle(
            id: operationID,
            habitID: habitID,
            dayKey: displayKey,
            createdAt: now
        )
        return TallyWidgetSnapshot(
            version: version,
            generatedAt: now,
            effectiveDayKey: displayKey,
            daySwitchHour: daySwitchHour,
            themeRaw: themeRaw,
            windowDayKeys: windowKeys,
            habits: updatedHabits,
            pendingToggles: (pendingToggles ?? []) + [operation]
        )
    }

    func widgetData(at now: Date, calendar: Calendar = .current) -> TallyWidgetData {
        let dateService = DateService.shared
        let actualDay = dateService.startOfEffectiveDay(for: now, daySwitchHour: daySwitchHour)
        let actualKey = TallyWidgetDayKey.key(for: actualDay, calendar: calendar)
        // If the clock or time zone moves behind the snapshot, keep showing the last known day.
        let displayKey = max(actualKey, effectiveDayKey)
        let displayDate = TallyWidgetDayKey.date(from: displayKey, calendar: calendar) ?? actualDay
        let theme = ThemeColor(rawValue: themeRaw) ?? .purple

        var indexByKey: [String: Int] = [:]
        for (index, key) in windowDayKeys.enumerated() {
            indexByKey[key] = index
        }

        func count(for habit: TallyWidgetHabitSnapshot, on key: String) -> Int {
            guard let index = indexByKey[key], habit.dailyCounts.indices.contains(index) else {
                return 0
            }
            return max(habit.dailyCounts[index], 0)
        }

        func isComplete(_ habit: TallyWidgetHabitSnapshot, on key: String) -> Bool {
            let value = count(for: habit, on: key)
            return habit.frequency == .daily ? value >= max(habit.dailyTarget, 1) : value > 0
        }

        let weekStartDay = dateService.startOfEffectiveWeek(for: displayDate, daySwitchHour: daySwitchHour)
        let weekStartKey = TallyWidgetDayKey.key(for: weekStartDay, calendar: calendar)

        let habitData = habits.map { habit -> TallyWidgetHabitData in
            let dailyTarget = max(habit.dailyTarget, 1)
            let weeklyTarget = max(habit.targetPerWeek, 1)
            let todayCount = count(for: habit, on: displayKey)
            let weekCount = windowDayKeys.reduce(0) { total, key in
                guard key >= weekStartKey, key <= displayKey else { return total }
                return total + count(for: habit, on: key)
            }

            let isCompletedToday: Bool
            let isGoalMet: Bool
            let dailyProgress: Double
            let detailText: String

            switch habit.frequency {
            case .daily:
                isCompletedToday = todayCount >= dailyTarget
                isGoalMet = isCompletedToday
                dailyProgress = isCompletedToday ? 1 : min(Double(todayCount) / Double(dailyTarget), 1)
                if dailyTarget == 1 {
                    detailText = isCompletedToday ? "Done today" : "Daily"
                } else {
                    detailText = "\(min(todayCount, dailyTarget))/\(dailyTarget) today"
                }
            case .weekly:
                isCompletedToday = todayCount > 0
                isGoalMet = weekCount >= weeklyTarget
                dailyProgress = isCompletedToday ? 1 : 0
                detailText = "\(weekCount)/\(weeklyTarget) this week"
            }

            return TallyWidgetHabitData(
                id: habit.id,
                name: habit.name,
                icon: habit.icon,
                colorHex: habit.colorHex,
                frequency: habit.frequency,
                dailyTarget: dailyTarget,
                weeklyTarget: weeklyTarget,
                todayCount: todayCount,
                weekCount: weekCount,
                isCompletedToday: isCompletedToday,
                isGoalMet: isGoalMet,
                dailyProgress: dailyProgress,
                detailText: detailText
            )
        }

        let weeklyHabits = habits.filter { $0.frequency == .weekly }
        let weekDays = (0..<Self.weekStripLength).map { index -> TallyWidgetWeekDay in
            let daysBack = Self.weekStripLength - 1 - index
            let day = calendar.date(byAdding: .day, value: -daysBack, to: displayDate) ?? displayDate
            let key = TallyWidgetDayKey.key(for: day, calendar: calendar)
            let completed = habits.filter { isComplete($0, on: key) }.count
            let weeklyCompleted = weeklyHabits.filter { isComplete($0, on: key) }.count
            return TallyWidgetWeekDay(
                key: key,
                date: day,
                completed: completed,
                total: habits.count,
                isToday: index == Self.weekStripLength - 1,
                weeklyCompleted: weeklyCompleted,
                weeklyTotal: weeklyHabits.count
            )
        }

        let weeklyWeekDays = weekDays.map { day in
            TallyWidgetWeekDay(
                key: day.key,
                date: day.date,
                completed: day.weeklyCompleted,
                total: day.weeklyTotal,
                isToday: day.isToday
            )
        }

        let activityWeeks = makeActivityWeeks(
            displayDate: displayDate,
            displayKey: displayKey,
            daySwitchHour: daySwitchHour,
            total: habits.count,
            earliestVisibleKey: windowDayKeys.first,
            completed: { key in habits.filter { isComplete($0, on: key) }.count },
            calendar: calendar
        )

        return TallyWidgetData(
            theme: theme,
            date: displayDate,
            effectiveDayKey: displayKey,
            daySwitchHour: daySwitchHour,
            totalHabits: habits.count,
            completedHabits: habitData.filter(\.isCompletedToday).count,
            weekDays: weekDays,
            weeklyWeekDays: weeklyWeekDays,
            activityWeeks: activityWeeks,
            habits: habitData
        )
    }
}

private func makeActivityWeeks(
    displayDate: Date,
    displayKey: String,
    daySwitchHour: Int,
    total: Int,
    earliestVisibleKey: String?,
    completed: (String) -> Int,
    calendar: Calendar
) -> [[TallyWidgetWeekDay]] {
    let weekStartDay = DateService.shared.startOfEffectiveWeek(for: displayDate, daySwitchHour: daySwitchHour)
    return (0..<7).map { weekIndex -> [TallyWidgetWeekDay] in
        let weekStart = calendar.date(byAdding: .day, value: -(6 - weekIndex) * 7, to: weekStartDay) ?? weekStartDay
        return (0..<7).map { dayOffset -> TallyWidgetWeekDay in
            let day = calendar.date(byAdding: .day, value: dayOffset, to: weekStart) ?? weekStart
            let key = TallyWidgetDayKey.key(for: day, calendar: calendar)
            let isFuture = key > displayKey
            let hasHistory = earliestVisibleKey.map { key >= $0 } ?? false
            let dayCompleted = (!isFuture && hasHistory) ? completed(key) : 0
            return TallyWidgetWeekDay(
                key: key,
                date: day,
                completed: dayCompleted,
                total: total,
                isToday: key == displayKey,
                isFuture: isFuture
            )
        }
    }
}

extension TallyWidgetData {
    static func empty(
        at now: Date,
        daySwitchHour: Int = 0,
        theme: ThemeColor = .purple,
        calendar: Calendar = .current
    ) -> TallyWidgetData {
        let day = DateService.shared.startOfEffectiveDay(for: now, daySwitchHour: daySwitchHour)
        let key = TallyWidgetDayKey.key(for: day, calendar: calendar)
        let weekDays = (0..<TallyWidgetSnapshot.weekStripLength).map { index -> TallyWidgetWeekDay in
            let offset = index - (TallyWidgetSnapshot.weekStripLength - 1)
            let date = calendar.date(byAdding: .day, value: offset, to: day) ?? day
            return TallyWidgetWeekDay(
                key: TallyWidgetDayKey.key(for: date, calendar: calendar),
                date: date,
                completed: 0,
                total: 0,
                isToday: index == TallyWidgetSnapshot.weekStripLength - 1
            )
        }
        let weeklyWeekDays = weekDays.map { day in
            TallyWidgetWeekDay(
                key: day.key,
                date: day.date,
                completed: 0,
                total: 0,
                isToday: day.isToday
            )
        }
        let activityWeeks = makeActivityWeeks(
            displayDate: day,
            displayKey: key,
            daySwitchHour: daySwitchHour,
            total: 0,
            earliestVisibleKey: key,
            completed: { _ in 0 },
            calendar: calendar
        )
        return TallyWidgetData(
            theme: theme,
            date: day,
            effectiveDayKey: key,
            daySwitchHour: daySwitchHour,
            totalHabits: 0,
            completedHabits: 0,
            weekDays: weekDays,
            weeklyWeekDays: weeklyWeekDays,
            activityWeeks: activityWeeks,
            habits: []
        )
    }
}

enum TallyWidgetStore {
    static func snapshotURL(in containerURL: URL) -> URL {
        containerURL.appendingPathComponent(TallyWidgetConstants.snapshotFileName, isDirectory: false)
    }

    @discardableResult
    static func save(_ snapshot: TallyWidgetSnapshot, to containerURL: URL? = TallyAppGroup.containerURL) -> Bool {
        guard let containerURL else { return false }
        do {
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: snapshotURL(in: containerURL), options: [.atomic])
            return true
        } catch {
            return false
        }
    }

    static func load(from containerURL: URL? = TallyAppGroup.containerURL) -> TallyWidgetSnapshot? {
        guard let containerURL,
              let data = try? Data(contentsOf: snapshotURL(in: containerURL)),
              let snapshot = try? JSONDecoder().decode(TallyWidgetSnapshot.self, from: data),
              snapshot.version == TallyWidgetSnapshot.currentVersion else {
            return nil
        }
        return snapshot
    }
}

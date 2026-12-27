//
//  WidgetSnapshotPublisher.swift
//  Tally
//
//  Projects the SwiftData store into the compact snapshot the Today widget reads.
//

import Foundation
import SwiftData
import WidgetKit

@MainActor
enum WidgetSnapshotPublisher {
    private static var isUITesting: Bool {
        ProcessInfo.processInfo.arguments.contains("--uitesting")
    }

    static func publish(context: ModelContext) {
        guard !isUITesting else { return }
        publish(context: context, now: DateService.now())
    }

    static func publish(
        context: ModelContext,
        now: Date,
        containerURL: URL? = TallyAppGroup.containerURL
    ) {
        let descriptor = FetchDescriptor<Habit>(
            sortBy: [SortDescriptor(\Habit.sortOrder), SortDescriptor(\Habit.createdAt)]
        )
        guard let habits = try? context.fetch(descriptor) else { return }

        let defaults = UserDefaults.standard
        let daySwitchHour = defaults.integer(forKey: "daySwitchHour")
        let themeRaw = defaults.string(forKey: "selectedTheme") ?? ThemeColor.purple.rawValue

        let snapshot = makeSnapshot(
            habits: habits,
            now: now,
            daySwitchHour: daySwitchHour,
            themeRaw: themeRaw
        )
        guard TallyWidgetStore.save(snapshot, to: containerURL) else { return }
        WidgetCenter.shared.reloadTimelines(ofKind: TallyWidgetConstants.kind)
    }

    /// Replays toggles queued by the widget extension into SwiftData, then writes a fresh
    /// snapshot without pending operations. Returns true when pending operations existed.
    @discardableResult
    static func reconcilePendingToggles(context: ModelContext) -> Bool {
        reconcilePendingToggles(context: context, now: DateService.now())
    }

    @discardableResult
    static func reconcilePendingToggles(
        context: ModelContext,
        now: Date,
        containerURL: URL? = TallyAppGroup.containerURL
    ) -> Bool {
        guard !isUITesting else { return false }
        guard let snapshot = TallyWidgetStore.load(from: containerURL),
              let pending = snapshot.pendingToggles,
              !pending.isEmpty else {
            return false
        }
        _ = applyPendingToggles(pending, context: context)
        publish(context: context, now: now, containerURL: containerURL)
        return true
    }

    /// Replays queued toggles in tap order using the same completion rules as the app.
    @discardableResult
    static func applyPendingToggles(
        _ pending: [TallyWidgetPendingToggle],
        context: ModelContext
    ) -> Bool {
        guard !pending.isEmpty else { return false }
        let descriptor = FetchDescriptor<Habit>()
        guard let habits = try? context.fetch(descriptor) else { return false }

        var habitsByID: [UUID: Habit] = [:]
        for habit in habits {
            habitsByID[habit.id] = habit
        }
        let ordered = pending.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        var applied = false
        for operation in ordered {
            guard let habit = habitsByID[operation.habitID],
                  let day = TallyWidgetDayKey.date(from: operation.dayKey) else {
                continue
            }
            habit.toggleCompletion(for: day, context: context)
            applied = true
        }
        if applied {
            try? context.save()
        }
        return applied
    }

    static func makeSnapshot(
        habits: [Habit],
        now: Date,
        daySwitchHour: Int,
        themeRaw: String,
        calendar: Calendar = .current
    ) -> TallyWidgetSnapshot {
        let effectiveDay = DateService.shared.startOfEffectiveDay(for: now, daySwitchHour: daySwitchHour)
        let historyLength = TallyWidgetSnapshot.historyLength
        let windowDates = (0..<historyLength).compactMap { index in
            calendar.date(byAdding: .day, value: index - (historyLength - 1), to: effectiveDay)
        }
        let windowDayKeys = windowDates.map { TallyWidgetDayKey.key(for: $0, calendar: calendar) }
        let orderedHabits = habits.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        let habitSnapshots = orderedHabits.map { habit -> TallyWidgetHabitSnapshot in
            let counts = windowDates.map { day -> Int in
                guard let entry = habit.entries.first(where: { calendar.isDate($0.date, inSameDayAs: day) }) else {
                    return 0
                }
                let normalized = entry.count > 0 ? entry.count : (entry.completed ? 1 : 0)
                return max(normalized, 0)
            }
            return TallyWidgetHabitSnapshot(
                id: habit.id,
                name: habit.name,
                icon: habit.icon,
                colorHex: habit.colorHex,
                frequency: habit.frequency == .weekly ? .weekly : .daily,
                targetPerWeek: max(habit.targetPerWeek, 1),
                dailyTarget: max(habit.dailyTarget, 1),
                dailyCounts: counts
            )
        }

        return TallyWidgetSnapshot(
            version: TallyWidgetSnapshot.currentVersion,
            generatedAt: now,
            effectiveDayKey: windowDayKeys.last ?? TallyWidgetDayKey.key(for: effectiveDay, calendar: calendar),
            daySwitchHour: daySwitchHour,
            themeRaw: themeRaw,
            windowDayKeys: windowDayKeys,
            habits: habitSnapshots
        )
    }
}

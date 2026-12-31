//
//  WidgetTests.swift
//  TallyTests
//

import Testing
import Foundation
import SwiftData
@testable import Tally

@Suite(.serialized)
@MainActor
struct WidgetTests {
    private var calendar: Calendar {
        var cal = Calendar.current
        cal.timeZone = TimeZone.current
        return cal
    }

    private func date(year: Int, month: Int, day: Int, hour: Int = 0, minute: Int = 0) -> Date {
        var cal = Calendar.current
        cal.timeZone = TimeZone.current
        return cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: 0))!
    }

    /// Two days into the current week according to Calendar.current, at noon.
    private var midWeekDay: Date {
        let anchor = date(year: 2026, month: 12, day: 27, hour: 12)
        let weekStart = DateService.shared.startOfEffectiveWeek(for: anchor, daySwitchHour: 0)
        let day = calendar.date(byAdding: .day, value: 2, to: weekStart)!
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day)!
    }

    private func makeSnapshot(
        at now: Date,
        daySwitchHour: Int = 0,
        themeRaw: String = "Purple",
        habits: [TallyWidgetHabitSnapshot]
    ) -> TallyWidgetSnapshot {
        let effectiveDay = DateService.shared.startOfEffectiveDay(for: now, daySwitchHour: daySwitchHour)
        let historyLength = TallyWidgetSnapshot.historyLength
        let keys = (0..<historyLength).compactMap { index -> String? in
            guard let day = calendar.date(byAdding: .day, value: index - (historyLength - 1), to: effectiveDay) else { return nil }
            return TallyWidgetDayKey.key(for: day, calendar: calendar)
        }
        return TallyWidgetSnapshot(
            version: TallyWidgetSnapshot.currentVersion,
            generatedAt: now,
            effectiveDayKey: keys.last ?? "",
            daySwitchHour: daySwitchHour,
            themeRaw: themeRaw,
            windowDayKeys: keys,
            habits: habits
        )
    }

    /// Builds a snapshot habit whose `counts` are aligned to the final days of the
    /// seven-week window, padding older days with zeroes.
    private func habitSnapshot(
        name: String,
        frequency: TallyWidgetHabitFrequency,
        targetPerWeek: Int = 7,
        dailyTarget: Int = 1,
        counts: [Int]
    ) -> TallyWidgetHabitSnapshot {
        let historyLength = TallyWidgetSnapshot.historyLength
        let alignedCounts: [Int]
        if counts.count >= historyLength {
            alignedCounts = Array(counts.suffix(historyLength))
        } else {
            alignedCounts = Array(repeating: 0, count: historyLength - counts.count) + counts
        }
        return TallyWidgetHabitSnapshot(
            id: UUID(),
            name: name,
            icon: "checkmark.circle",
            colorHex: "#4CAF50",
            frequency: frequency,
            targetPerWeek: targetPerWeek,
            dailyTarget: dailyTarget,
            dailyCounts: alignedCounts
        )
    }

    /// Builds a full seven-week count array from explicit day-key counts.
    private func fullCounts(
        at now: Date,
        daySwitchHour: Int = 0,
        valuesByDayOffset: [Int: Int]
    ) -> [Int] {
        let historyLength = TallyWidgetSnapshot.historyLength
        return (0..<historyLength).map { index in
            valuesByDayOffset[index - (historyLength - 1)] ?? 0
        }
    }

    private func addEntry(
        to habit: Habit,
        on date: Date,
        completed: Bool,
        count: Int,
        context: ModelContext
    ) {
        let entry = HabitEntry(date: date, completed: completed, count: count)
        entry.habit = habit
        habit.entries.append(entry)
        context.insert(entry)
    }

    // MARK: - Snapshot Evaluation

    @Test func dailyAndWeeklyProgressMatchAppRules() throws {
        let today = midWeekDay
        let weekStart = DateService.shared.startOfEffectiveWeek(for: today, daySwitchHour: 0)
        let weekStartIndex = calendar.dateComponents([.day], from: calendar.startOfDay(for: today), to: weekStart).day.map { (TallyWidgetSnapshot.historyLength - 1) + $0 } ?? (TallyWidgetSnapshot.historyLength - 1)

        let hydrate = habitSnapshot(name: "Hydrate", frequency: .daily, dailyTarget: 2, counts: [2, 2, 2, 2, 1, 1, 1])
        let read = habitSnapshot(name: "Read", frequency: .daily, counts: [1, 0, 1, 0, 1, 1, 1])
        let workout = habitSnapshot(name: "Workout", frequency: .weekly, targetPerWeek: 4, counts: [1, 1, 1, 1, 1, 0, 2])
        let snapshot = makeSnapshot(at: today, themeRaw: "Blue", habits: [hydrate, read, workout])

        let data = snapshot.widgetData(at: today)
        #expect(data.theme == .blue)
        #expect(data.totalHabits == 3)
        #expect(data.completedHabits == 2)

        let hydrateData = try #require(data.habits.first { $0.name == "Hydrate" })
        #expect(!hydrateData.isCompletedToday)
        #expect(hydrateData.dailyProgress == 0.5)
        #expect(hydrateData.detailText == "1/2 today")
        #expect(!hydrateData.isGoalMet)

        let readData = try #require(data.habits.first { $0.name == "Read" })
        #expect(readData.isCompletedToday)
        #expect(readData.detailText == "Done today")

        // Window spans seven weeks and today is two days into the current week.
        #expect(weekStartIndex == TallyWidgetSnapshot.historyLength - 3)
        #expect(workout.dailyCounts[weekStartIndex...].reduce(0, +) == 3)
        let workoutData = try #require(data.habits.first { $0.name == "Workout" })
        #expect(workoutData.isCompletedToday)
        #expect(workoutData.weekCount == 3)
        #expect(workoutData.detailText == "3/4 this week")
        #expect(!workoutData.isGoalMet)

        #expect(data.weekDays.count == 7)
        #expect(data.weekDays.last?.isToday == true)
        #expect(data.weekDays.last?.completed == 2) // Read and Workout
        #expect(data.weekDays[5].completed == 1) // Read only
        #expect(data.weekDays[4].completed == 2) // Read and Workout (1)
    }

    @Test func configuredDaySwitchHourRollsTheWidgetWithoutAppLaunch() throws {
        let base = midWeekDay
        let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: base))!
        let read = habitSnapshot(name: "Read", frequency: .daily, counts: [1, 1, 1, 1, 0, 0, 1])
        let workout = habitSnapshot(name: "Workout", frequency: .weekly, targetPerWeek: 4, counts: [0, 0, 0, 0, 1, 0, 2])
        let snapshot = makeSnapshot(at: base, daySwitchHour: 3, habits: [read, workout])
        let baseKey = snapshot.effectiveDayKey
        let nextKey = TallyWidgetDayKey.key(for: nextDay, calendar: calendar)

        let beforeBoundary = snapshot.widgetData(at: calendar.date(byAdding: .hour, value: 2, to: nextDay)!)
        #expect(beforeBoundary.effectiveDayKey == baseKey)
        #expect(beforeBoundary.completedHabits == 2)
        let readBefore = try #require(beforeBoundary.habits.first { $0.name == "Read" })
        #expect(readBefore.isCompletedToday)
        #expect(readBefore.detailText == "Done today")

        let atBoundary = snapshot.widgetData(at: calendar.date(byAdding: .hour, value: 3, to: nextDay)!)
        #expect(atBoundary.effectiveDayKey == nextKey)
        #expect(atBoundary.completedHabits == 0)
        let readAfter = try #require(atBoundary.habits.first { $0.name == "Read" })
        #expect(!readAfter.isCompletedToday)
        #expect(readAfter.detailText == "Daily")
        let workoutAfter = try #require(atBoundary.habits.first { $0.name == "Workout" })
        #expect(!workoutAfter.isCompletedToday)
        #expect(workoutAfter.detailText == "3/4 this week")
        #expect(atBoundary.weekDays.last?.key == nextKey)
        #expect(atBoundary.weekDays.last?.completed == 0)
        #expect(atBoundary.weekDays[5].key == baseKey)
        #expect(atBoundary.weekDays[5].completed == 2)
    }

    @Test func weeklyProgressResetsWhenTheWeekRollsOver() throws {
        let base = midWeekDay
        let weekStart = DateService.shared.startOfEffectiveWeek(for: base, daySwitchHour: 0)
        let nextWeekStart = calendar.date(byAdding: .day, value: 7, to: weekStart)!
        let nextWeekNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: nextWeekStart)!
        let workout = habitSnapshot(name: "Workout", frequency: .weekly, targetPerWeek: 4, counts: [1, 1, 1, 1, 1, 3, 2])
        let snapshot = makeSnapshot(at: base, habits: [workout])

        let data = snapshot.widgetData(at: nextWeekNoon)
        let habitData = try #require(data.habits.first)
        #expect(habitData.weekCount == 0)
        #expect(habitData.detailText == "0/4 this week")
        #expect(!habitData.isCompletedToday)
        #expect(!habitData.isGoalMet)
        #expect(data.completedHabits == 0)
        #expect(data.weekDays.last?.completed == 0)
    }

    @Test func todayAndWeeklySectionProgressSummarizeGoals() throws {
        let today = midWeekDay
        let hydrate = habitSnapshot(name: "Hydrate", frequency: .daily, dailyTarget: 2, counts: [0, 0, 0, 0, 0, 0, 1])
        let read = habitSnapshot(name: "Read", frequency: .daily, counts: [0, 0, 0, 0, 0, 0, 1])
        let workout = habitSnapshot(name: "Workout", frequency: .weekly, targetPerWeek: 3, counts: [0, 0, 0, 0, 1, 1, 1])
        let stretch = habitSnapshot(name: "Stretch", frequency: .weekly, targetPerWeek: 2, counts: [0, 0, 0, 0, 1, 0, 0])
        let snapshot = makeSnapshot(at: today, habits: [hydrate, read, workout, stretch])

        let data = snapshot.widgetData(at: today)
        #expect(data.totalHabits == 4)
        #expect(data.completedHabits == 2) // Read and Workout done today
        #expect(data.todayProgress == 0.5)
        #expect(data.dailyHabits.map(\.name) == ["Hydrate", "Read"])
        #expect(data.weeklyHabits.map(\.name) == ["Workout", "Stretch"])
        #expect(data.hasWeeklyGoals)
        #expect(data.weeklyGoalsMet == 1)
        #expect(data.weeklyCompletedUnits == 4) // Workout 3/3, Stretch 1/2
        #expect(data.weeklyTargetUnits == 5)
        #expect(data.weeklyProgress == 0.8)
        #expect(data.weeklyWeekDays.map(\.completed) == [0, 0, 0, 0, 2, 1, 1])
        #expect(data.weeklyWeekDays.allSatisfy { $0.total == 2 })

        let workoutData = try #require(data.habits.first { $0.name == "Workout" })
        #expect(workoutData.weeklyProgress == 1)
        let stretchData = try #require(data.habits.first { $0.name == "Stretch" })
        #expect(stretchData.weeklyProgress == 0.5)
        let hydrateData = try #require(data.habits.first { $0.name == "Hydrate" })
        #expect(hydrateData.weeklyProgress == 0)
    }

    @Test func activityGridShowsSevenAlignedWeeksAndFutureDays() throws {
        let today = midWeekDay
        let dailyCounts = fullCounts(at: today, valuesByDayOffset: [-2: 1])
        let weeklyCounts = fullCounts(at: today, valuesByDayOffset: [-2: 1, 0: 1])
        let read = habitSnapshot(name: "Read", frequency: .daily, counts: dailyCounts)
        let workout = habitSnapshot(name: "Workout", frequency: .weekly, targetPerWeek: 3, counts: weeklyCounts)
        let snapshot = makeSnapshot(at: today, habits: [read, workout])

        let data = snapshot.widgetData(at: today)
        #expect(data.activityWeeks.count == 7)
        #expect(data.activityWeeks.allSatisfy { $0.count == 7 })

        let weekStart = DateService.shared.startOfEffectiveWeek(for: today, daySwitchHour: 0)
        let expectedFirst = calendar.date(byAdding: .day, value: -42, to: weekStart)!
        let expectedLast = calendar.date(byAdding: .day, value: 6, to: weekStart)!
        #expect(data.activityWeeks[0][0].key == TallyWidgetDayKey.key(for: expectedFirst, calendar: calendar))
        #expect(data.activityWeeks[6][6].key == TallyWidgetDayKey.key(for: expectedLast, calendar: calendar))

        let allCells = data.activityWeeks.flatMap { $0 }
        let todayCells = allCells.filter(\.isToday)
        #expect(todayCells.count == 1)
        let todayCell = try #require(todayCells.first)
        #expect(todayCell.key == data.effectiveDayKey)
        #expect(todayCell.completed == 1) // weekly habit only
        #expect(todayCell.total == 2)
        #expect(todayCell.ratio == 0.5)

        let historyLength = TallyWidgetSnapshot.historyLength
        let sundayCell = try #require(allCells.first { $0.key == snapshot.windowDayKeys[historyLength - 3] })
        #expect(sundayCell.completed == 2)
        #expect(sundayCell.total == 2)
        #expect(sundayCell.ratio == 1)

        let mondayCell = try #require(allCells.first { $0.key == snapshot.windowDayKeys[historyLength - 2] })
        #expect(mondayCell.completed == 0)
        #expect(mondayCell.ratio == 0)

        let futureCells = allCells.filter(\.isFuture)
        #expect(futureCells.count == 4) // Wednesday through Saturday
        #expect(futureCells.allSatisfy { $0.key > data.effectiveDayKey && $0.completed == 0 })
        #expect(futureCells.allSatisfy { $0.total == 2 })
        #expect(data.activityWeeks[0].allSatisfy { $0.completed == 0 && !$0.isFuture })
    }

    @Test func emptyWidgetDataBuildsSevenWeekGridWithFutureDays() {
        let data = TallyWidgetData.empty(at: midWeekDay, calendar: calendar)
        let allCells = data.activityWeeks.flatMap { $0 }

        #expect(data.activityWeeks.count == 7)
        #expect(data.activityWeeks.allSatisfy { $0.count == 7 })
        #expect(allCells.filter(\.isToday).count == 1)
        #expect(allCells.filter(\.isFuture).count == 4)
        #expect(allCells.allSatisfy { $0.completed == 0 && $0.total == 0 })
        #expect(data.todayProgress == 0)
        #expect(data.weeklyProgress == 0)
        #expect(!data.hasWeeklyGoals)
    }

    @Test func legacySevenDaySnapshotStillRendersAndExtendsWhenToggled() throws {
        let today = midWeekDay
        let effectiveDay = DateService.shared.startOfEffectiveDay(for: today, daySwitchHour: 0)
        let keys = (0..<7).compactMap { index -> String? in
            guard let day = calendar.date(byAdding: .day, value: index - 6, to: effectiveDay) else { return nil }
            return TallyWidgetDayKey.key(for: day, calendar: calendar)
        }
        let read = TallyWidgetHabitSnapshot(
            id: UUID(),
            name: "Read",
            icon: "book.fill",
            colorHex: "#BA68C8",
            frequency: .daily,
            targetPerWeek: 7,
            dailyTarget: 1,
            dailyCounts: [0, 0, 0, 0, 1, 1, 1]
        )
        let snapshot = TallyWidgetSnapshot(
            version: TallyWidgetSnapshot.currentVersion,
            generatedAt: today,
            effectiveDayKey: try #require(keys.last),
            daySwitchHour: 0,
            themeRaw: "Purple",
            windowDayKeys: keys,
            habits: [read]
        )

        let data = snapshot.widgetData(at: today)
        #expect(data.completedHabits == 1)
        #expect(data.todayProgress == 1)
        #expect(data.weekDays.map(\.key) == keys)
        #expect(data.activityWeeks.count == 7)
        let earliestKey = try #require(keys.first)
        #expect(data.activityWeeks.flatMap { $0 }.allSatisfy { $0.completed == 0 || $0.key >= earliestKey })

        let toggled = try #require(snapshot.toggling(habitID: read.id, at: today, operationID: UUID()))
        #expect(toggled.windowDayKeys.count == TallyWidgetSnapshot.historyLength)
        #expect(Array(toggled.windowDayKeys.suffix(7)) == keys)
        let counts = try #require(toggled.habits.first?.dailyCounts)
        #expect(counts.count == TallyWidgetSnapshot.historyLength)
        #expect(Array(counts.suffix(7)) == [0, 0, 0, 0, 1, 1, 0])
    }

    // MARK: - Interactive Toggles

    @Test func togglingAppliesTallyRulesAndQueuesPendingOperations() throws {
        let now = midWeekDay
        let hydrate = habitSnapshot(name: "Hydrate", frequency: .daily, dailyTarget: 2, counts: [0, 0, 0, 0, 0, 0, 0])
        let read = habitSnapshot(name: "Read", frequency: .daily, counts: [0, 0, 0, 0, 0, 0, 0])
        let workout = habitSnapshot(name: "Workout", frequency: .weekly, targetPerWeek: 4, counts: [0, 0, 0, 0, 0, 0, 0])
        let snapshot = makeSnapshot(at: now, habits: [hydrate, read, workout])

        #expect(snapshot.toggling(habitID: UUID(), at: now) == nil)

        let firstOperation = UUID()
        let afterOne = try #require(snapshot.toggling(habitID: hydrate.id, at: now, operationID: firstOperation))
        #expect(afterOne.habits.first { $0.id == hydrate.id }?.dailyCounts.last == 1)
        #expect(afterOne.pendingToggles == [
            TallyWidgetPendingToggle(
                id: firstOperation,
                habitID: hydrate.id,
                dayKey: snapshot.effectiveDayKey,
                createdAt: now
            )
        ])

        let afterOneData = afterOne.widgetData(at: now)
        #expect(afterOneData.completedHabits == 0)
        #expect(afterOneData.nextIncompleteHabit?.name == "Hydrate")
        #expect(afterOneData.habits.first { $0.id == hydrate.id }?.detailText == "1/2 today")

        let afterTwo = try #require(afterOne.toggling(habitID: hydrate.id, at: now, operationID: UUID()))
        #expect(afterTwo.habits.first { $0.id == hydrate.id }?.dailyCounts.last == 2)
        #expect(afterTwo.widgetData(at: now).completedHabits == 1)

        let afterReset = try #require(afterTwo.toggling(habitID: hydrate.id, at: now, operationID: UUID()))
        #expect(afterReset.habits.first { $0.id == hydrate.id }?.dailyCounts.last == 0)
        #expect(afterReset.pendingToggles?.count == 3)

        let weeklyDone = try #require(snapshot.toggling(habitID: workout.id, at: now, operationID: UUID()))
        #expect(weeklyDone.habits.first { $0.id == workout.id }?.dailyCounts.last == 1)
        let weeklyReset = try #require(weeklyDone.toggling(habitID: workout.id, at: now, operationID: UUID()))
        #expect(weeklyReset.habits.first { $0.id == workout.id }?.dailyCounts.last == 0)

        let readDone = try #require(afterTwo.toggling(habitID: read.id, at: now, operationID: UUID()))
        let allDone = try #require(readDone.toggling(habitID: workout.id, at: now, operationID: UUID()))
        let allDoneData = allDone.widgetData(at: now)
        #expect(allDoneData.completedHabits == 3)
        #expect(allDoneData.nextIncompleteHabit == nil)
    }

    @Test func togglingShiftsStaleWindowAndPreservesOverlap() throws {
        let base = midWeekDay
        let later = calendar.date(byAdding: .day, value: 2, to: base)!
        let read = habitSnapshot(name: "Read", frequency: .daily, counts: [1, 1, 0, 1, 1, 0, 1])
        let snapshot = makeSnapshot(at: base, habits: [read])
        let baseKeys = snapshot.windowDayKeys
        let laterKey = TallyWidgetDayKey.key(for: calendar.startOfDay(for: later), calendar: calendar)
        let historyLength = TallyWidgetSnapshot.historyLength
        let overlap = historyLength - 2

        let toggled = try #require(snapshot.toggling(habitID: read.id, at: later, operationID: UUID()))
        #expect(toggled.effectiveDayKey == laterKey)
        #expect(toggled.windowDayKeys.count == historyLength)
        #expect(toggled.windowDayKeys.last == laterKey)
        #expect(Array(toggled.windowDayKeys.prefix(overlap)) == Array(baseKeys.suffix(overlap)))

        let counts = try #require(toggled.habits.first?.dailyCounts)
        #expect(Array(counts.prefix(overlap)) == Array(read.dailyCounts.suffix(overlap)))
        #expect(counts[overlap] == 0)
        #expect(counts[historyLength - 1] == 1)
        #expect(toggled.pendingToggles?.first?.dayKey == laterKey)
        #expect(toggled.widgetData(at: later).completedHabits == 1)
    }

    @Test func snapshotWithoutPendingTogglesDecodesAsLegacySnapshot() throws {
        let now = midWeekDay
        let read = habitSnapshot(name: "Read", frequency: .daily, counts: [0, 0, 0, 0, 0, 0, 0])
        let snapshot = makeSnapshot(at: now, habits: [read])
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(TallyWidgetSnapshot.self, from: data)

        #expect(decoded == snapshot)
        #expect(decoded.pendingToggles == nil)
        let toggled = try #require(decoded.toggling(habitID: read.id, at: now))
        #expect(toggled.pendingToggles?.count == 1)
    }

    @Test func reconcileReplaysWidgetTogglesIntoSwiftDataAndClearsQueue() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tally-widget-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let defaults = UserDefaults.standard
        let previousSwitchHour = defaults.object(forKey: "daySwitchHour")
        let previousTheme = defaults.object(forKey: "selectedTheme")
        defer {
            if let previousSwitchHour {
                defaults.set(previousSwitchHour, forKey: "daySwitchHour")
            } else {
                defaults.removeObject(forKey: "daySwitchHour")
            }
            if let previousTheme {
                defaults.set(previousTheme, forKey: "selectedTheme")
            } else {
                defaults.removeObject(forKey: "selectedTheme")
            }
        }
        defaults.set(0, forKey: "daySwitchHour")
        defaults.set("Purple", forKey: "selectedTheme")

        let container = try ModelContainer(
            for: Habit.self,
            HabitEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let now = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: calendar.startOfDay(for: midWeekDay))!

        let hydrate = Habit(name: "Hydrate", icon: "drop.fill", colorHex: "#4FC3F7", frequency: .daily, dailyTarget: 2, sortOrder: 0)
        let read = Habit(name: "Read", icon: "book.fill", colorHex: "#BA68C8", frequency: .daily, sortOrder: 1)
        let workout = Habit(name: "Workout", icon: "figure.run", colorHex: "#FF7043", frequency: .weekly, targetPerWeek: 4, sortOrder: 2)
        context.insert(hydrate)
        context.insert(read)
        context.insert(workout)
        try context.save()

        var snapshot = WidgetSnapshotPublisher.makeSnapshot(
            habits: [hydrate, read, workout],
            now: now,
            daySwitchHour: 0,
            themeRaw: "Purple",
            calendar: calendar
        )
        // Widget taps before the app opens: Hydrate twice (0 -> 1 -> 2), Read twice
        // (complete then undo) and Workout once.
        snapshot = try #require(snapshot.toggling(habitID: hydrate.id, at: now))
        snapshot = try #require(snapshot.toggling(habitID: hydrate.id, at: now))
        snapshot = try #require(snapshot.toggling(habitID: read.id, at: now))
        snapshot = try #require(snapshot.toggling(habitID: read.id, at: now))
        snapshot = try #require(snapshot.toggling(habitID: workout.id, at: now))
        #expect(snapshot.pendingToggles?.count == 5)
        #expect(TallyWidgetStore.save(snapshot, to: directory))

        #expect(WidgetSnapshotPublisher.reconcilePendingToggles(context: context, now: now, containerURL: directory))

        let today = DateService.shared.startOfEffectiveDay(for: now, daySwitchHour: 0)
        let hydrateEntry = try #require(hydrate.entries.first { calendar.isDate($0.date, inSameDayAs: today) })
        #expect(hydrateEntry.count == 2)
        #expect(hydrateEntry.completed)
        let readEntry = try #require(read.entries.first { calendar.isDate($0.date, inSameDayAs: today) })
        #expect(readEntry.count == 0)
        #expect(!readEntry.completed)
        let workoutEntry = try #require(workout.entries.first { calendar.isDate($0.date, inSameDayAs: today) })
        #expect(workoutEntry.count == 1)
        #expect(workoutEntry.completed)

        let published = try #require(TallyWidgetStore.load(from: directory))
        #expect(published.pendingToggles == nil)
        let data = published.widgetData(at: now, calendar: calendar)
        #expect(data.completedHabits == 2)
        #expect(data.habits.first { $0.name == "Hydrate" }?.detailText == "2/2 today")
        #expect(data.habits.first { $0.name == "Read" }?.detailText == "Daily")
        #expect(data.habits.first { $0.name == "Workout" }?.detailText == "1/4 this week")

        #expect(!WidgetSnapshotPublisher.reconcilePendingToggles(context: context, now: now, containerURL: directory))
    }

    // MARK: - App Group Resolution

    @Test func resolvesRenamedAppGroupForSideloadedBuilds() {
        let canonical = "group.giraycoskun.dev.Tally"
        let renamed = canonical + ".ABC1234567"
        let other = "group.unrelated.shared"

        #expect(TallyAppGroup.candidateGroups(configured: canonical, altStoreGroups: [], profileGroups: []) == [canonical])

        let altStoreChoice = TallyAppGroup.resolveIdentifier(
            configured: canonical,
            altStoreGroups: [renamed],
            profileGroups: [],
            isEntitled: { $0 == renamed }
        )
        #expect(altStoreChoice == renamed)

        let profileChoice = TallyAppGroup.resolveIdentifier(
            configured: canonical,
            altStoreGroups: [],
            profileGroups: [renamed],
            isEntitled: { $0 == renamed }
        )
        #expect(profileChoice == renamed)

        let derivedBeforeUnrelated = TallyAppGroup.resolveIdentifier(
            configured: canonical,
            altStoreGroups: [other],
            profileGroups: [renamed],
            isEntitled: { $0 == other || $0 == renamed }
        )
        #expect(derivedBeforeUnrelated == renamed)

        let deterministic = TallyAppGroup.resolveIdentifier(
            configured: canonical,
            altStoreGroups: [canonical + ".ZZZ1234567", canonical + ".ABC1234567"],
            profileGroups: [],
            isEntitled: { $0 != canonical }
        )
        #expect(deterministic == renamed)

        let noGrant = TallyAppGroup.resolveIdentifier(
            configured: canonical,
            altStoreGroups: ["$(TALLY_APP_GROUP_ID)", renamed],
            profileGroups: [renamed],
            isEntitled: { _ in false }
        )
        #expect(noGrant == canonical)
        #expect(TallyAppGroup.candidateGroups(
            configured: " \(canonical) ",
            altStoreGroups: [renamed, renamed],
            profileGroups: [canonical]
        ) == [canonical, renamed])
    }

    @Test func readsAppGroupsFromProvisioningProfilePayload() {
        let renamed = "group.giraycoskun.dev.Tally.ABC1234567"
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Entitlements</key>
            <dict>
                <key>com.apple.security.application-groups</key>
                <array>
                    <string>\(renamed)</string>
                    <string>not-a-group</string>
                </array>
            </dict>
        </dict>
        </plist>
        """
        var blob = Data([0x30, 0x82, 0x01, 0x02])
        blob.append(Data("cms-prefix".utf8))
        blob.append(Data(xml.utf8))
        blob.append(Data("cms-suffix".utf8))

        #expect(TallyAppGroup.profileAppGroups(from: blob) == [renamed])
        #expect(TallyAppGroup.profileAppGroups(from: Data("no plist here".utf8)).isEmpty)
        #expect(TallyAppGroup.altStoreGroups(from: renamed) == [renamed])
        #expect(TallyAppGroup.altStoreGroups(from: [renamed, 42]) == [renamed])
    }

    // MARK: - Publisher and Store

    @Test func publisherProjectsSwiftDataCountsIntoSevenWeekSnapshot() throws {
        let container = try ModelContainer(
            for: Habit.self,
            HabitEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let now = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: calendar.startOfDay(for: midWeekDay))!
        let effectiveDay = DateService.shared.startOfEffectiveDay(for: now, daySwitchHour: 3)
        let window = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0 - 6, to: effectiveDay) }

        let workout = Habit(
            name: "Workout",
            icon: "figure.run",
            colorHex: "#FF7043",
            frequency: .weekly,
            targetPerWeek: 4,
            sortOrder: 0
        )
        let hydrate = Habit(
            name: "Hydrate",
            icon: "drop.fill",
            colorHex: "#4FC3F7",
            frequency: .daily,
            dailyTarget: 2,
            sortOrder: 1
        )
        let read = Habit(
            name: "Read",
            icon: "book.fill",
            colorHex: "#BA68C8",
            frequency: .daily,
            sortOrder: 2
        )
        context.insert(workout)
        context.insert(hydrate)
        context.insert(read)

        addEntry(to: workout, on: window[3], completed: true, count: 1, context: context)
        addEntry(to: workout, on: window[6], completed: true, count: 1, context: context)
        addEntry(to: hydrate, on: window[0], completed: true, count: 0, context: context)
        addEntry(to: hydrate, on: window[4], completed: true, count: 2, context: context)
        addEntry(to: hydrate, on: window[5], completed: true, count: 0, context: context)
        addEntry(to: hydrate, on: window[6], completed: false, count: 1, context: context)
        try context.save()

        let snapshot = WidgetSnapshotPublisher.makeSnapshot(
            habits: [hydrate, workout, read],
            now: now,
            daySwitchHour: 3,
            themeRaw: "Teal",
            calendar: calendar
        )

        #expect(snapshot.version == TallyWidgetSnapshot.currentVersion)
        #expect(snapshot.daySwitchHour == 3)
        #expect(snapshot.themeRaw == "Teal")
        #expect(snapshot.windowDayKeys.count == TallyWidgetSnapshot.historyLength)
        #expect(snapshot.windowDayKeys.count == 49)
        #expect(snapshot.effectiveDayKey == snapshot.windowDayKeys.last)
        #expect(snapshot.habits.map(\.name) == ["Workout", "Hydrate", "Read"])
        #expect(Array(snapshot.habits[0].dailyCounts.suffix(7)) == [0, 0, 0, 1, 0, 0, 1])
        #expect(Array(snapshot.habits[1].dailyCounts.suffix(7)) == [1, 0, 0, 0, 2, 1, 1])
        #expect(Array(snapshot.habits[2].dailyCounts.suffix(7)) == [0, 0, 0, 0, 0, 0, 0])
        #expect(Array(snapshot.habits[0].dailyCounts.prefix(42)) == Array(repeating: 0, count: 42))

        let data = snapshot.widgetData(at: now, calendar: calendar)
        #expect(data.theme == .teal)
        #expect(data.totalHabits == 3)
        #expect(data.completedHabits == 1)
        #expect(data.habits.first { $0.name == "Hydrate" }?.detailText == "1/2 today")
    }

    @Test func storeRoundTripsSnapshotAndRejectsOtherVersionsOrCorruption() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tally-widget-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let now = date(year: 2026, month: 12, day: 27, hour: 12)
        let snapshot = makeSnapshot(
            at: now,
            themeRaw: "Orange",
            habits: [habitSnapshot(name: "Read", frequency: .daily, counts: [1, 1, 1, 1, 1, 1, 1])]
        )
        #expect(TallyWidgetStore.save(snapshot, to: directory))
        #expect(TallyWidgetStore.load(from: directory) == snapshot)

        let future = TallyWidgetSnapshot(
            version: TallyWidgetSnapshot.currentVersion + 1,
            generatedAt: snapshot.generatedAt,
            effectiveDayKey: snapshot.effectiveDayKey,
            daySwitchHour: snapshot.daySwitchHour,
            themeRaw: snapshot.themeRaw,
            windowDayKeys: snapshot.windowDayKeys,
            habits: snapshot.habits
        )
        #expect(TallyWidgetStore.save(future, to: directory))
        #expect(TallyWidgetStore.load(from: directory) == nil)

        try Data("not json".utf8).write(to: TallyWidgetStore.snapshotURL(in: directory))
        #expect(TallyWidgetStore.load(from: directory) == nil)
        #expect(TallyWidgetStore.load(from: nil) == nil)
    }
}

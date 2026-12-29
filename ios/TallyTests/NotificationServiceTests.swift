//
//  NotificationServiceTests.swift
//  TallyTests
//

import Testing
import Foundation
import SwiftData
import UserNotifications
@testable import Tally

@Suite(.serialized)
struct NotificationServiceTests {

    @Test func periodicHoursTerminateForNonPositiveInterval() {
        #expect(NotificationService.periodicReminderHours(startHour: 8, endHour: 12, intervalHours: 0) == [8, 9, 10, 11, 12])
    }

    @Test func periodicHoursRespectRangeAndInterval() {
        #expect(NotificationService.periodicReminderHours(startHour: 8, endHour: 14, intervalHours: 2) == [8, 10, 12, 14])
        #expect(NotificationService.periodicReminderHours(startHour: 14, endHour: 8, intervalHours: 2).isEmpty)
    }

    @Test func remindersAreEnabledByDefault() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: NotificationService.notificationsEnabledKey)
        defer {
            if let previous {
                defaults.set(previous, forKey: NotificationService.notificationsEnabledKey)
            } else {
                defaults.removeObject(forKey: NotificationService.notificationsEnabledKey)
            }
        }

        defaults.removeObject(forKey: NotificationService.notificationsEnabledKey)
        #expect(NotificationService.isRemindersEnabled)
        defaults.set(false, forKey: NotificationService.notificationsEnabledKey)
        #expect(!NotificationService.isRemindersEnabled)
    }

    @Test @MainActor func disabledReminderSettingPreventsScheduling() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: NotificationService.notificationsEnabledKey)
        defer {
            if let previous {
                defaults.set(previous, forKey: NotificationService.notificationsEnabledKey)
            } else {
                defaults.removeObject(forKey: NotificationService.notificationsEnabledKey)
            }
        }

        defaults.set(false, forKey: NotificationService.notificationsEnabledKey)
        let habit = Habit(name: "Reminder Test", reminderTime: Date(), reminderEnabled: true, reminderType: .single)
        #expect(NotificationService.plannedReminders(for: habit, now: Date()).isEmpty)
    }

    @Test @MainActor func completedHabitKeepsTomorrowsReminderQueued() throws {
        let defaults = UserDefaults.standard
        let previousEnabled = defaults.object(forKey: NotificationService.notificationsEnabledKey)
        let previousSwitchHour = defaults.object(forKey: "daySwitchHour")
        defer {
            if let previousEnabled {
                defaults.set(previousEnabled, forKey: NotificationService.notificationsEnabledKey)
            } else {
                defaults.removeObject(forKey: NotificationService.notificationsEnabledKey)
            }
            if let previousSwitchHour {
                defaults.set(previousSwitchHour, forKey: "daySwitchHour")
            } else {
                defaults.removeObject(forKey: "daySwitchHour")
            }
        }

        defaults.set(true, forKey: NotificationService.notificationsEnabledKey)
        defaults.set(0, forKey: "daySwitchHour")

        let container = try ModelContainer(
            for: Habit.self,
            HabitEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let calendar = Calendar.current
        let now = Date()
        let reminderTime = calendar.date(bySettingHour: 9, minute: 30, second: 0, of: now)!
        let habit = Habit(name: "Future Reminder", reminderTime: reminderTime, reminderEnabled: true, reminderType: .single)
        context.insert(habit)
        habit.toggleCompletion(for: now, context: context)

        let planned = NotificationService.plannedReminders(for: habit, now: now)
        #expect(planned.count == 1)
        let reminder = try #require(planned.first)
        #expect(reminder.identifier == "\(habit.id.uuidString)-single-0")
        #expect(!reminder.repeats)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: DateService.shared.startOfEffectiveDay(for: now))!
        let expectedDay = calendar.dateComponents([.year, .month, .day], from: tomorrow)
        #expect(reminder.dateComponents.year == expectedDay.year)
        #expect(reminder.dateComponents.month == expectedDay.month)
        #expect(reminder.dateComponents.day == expectedDay.day)
        #expect(reminder.dateComponents.hour == 9)
        #expect(reminder.dateComponents.minute == 30)

        let fresh = Habit(name: "Fresh", reminderTime: reminderTime, reminderEnabled: true, reminderType: .single)
        let repeating = try #require(NotificationService.plannedReminders(for: fresh, now: now).first)
        #expect(repeating.repeats)
        #expect(repeating.dateComponents.hour == 9)
        #expect(repeating.dateComponents.minute == 30)
    }

    @Test func habitIdParsesCurrentAndLegacyNotificationIdentifiers() {
        let habitId = UUID(uuidString: "12345678-1234-1234-1234-123456789ABC")!
        #expect(NotificationService.habitId(fromNotificationIdentifier: habitId.uuidString) == habitId)
        #expect(NotificationService.habitId(fromNotificationIdentifier: "\(habitId.uuidString)-single-3") == habitId)
        #expect(NotificationService.habitId(fromNotificationIdentifier: "\(habitId.uuidString)-periodic-11") == habitId)
        #expect(NotificationService.habitId(fromNotificationIdentifier: "short") == nil)
        #expect(NotificationService.habitId(fromNotificationIdentifier: "not-a-uuid-but-long-enough-identifier") == nil)
    }

    @Test func reminderCategoryOffersMarkDoneAction() throws {
        let category = NotificationService.reminderCategory
        #expect(category.identifier == NotificationService.reminderCategoryIdentifier)
        #expect(category.actions.count == 1)

        let action = try #require(category.actions.first)
        #expect(action.identifier == NotificationService.markDoneActionIdentifier)
        #expect(action.title == "Mark Done")
        #expect(!action.options.contains(.foreground))
    }

    @Test @MainActor func markDoneIncrementsMultiCountHabitOnceAndNeverUndoesCompletion() throws {
        let defaults = UserDefaults.standard
        let previousSwitchHour = defaults.object(forKey: "daySwitchHour")
        defer {
            if let previousSwitchHour {
                defaults.set(previousSwitchHour, forKey: "daySwitchHour")
            } else {
                defaults.removeObject(forKey: "daySwitchHour")
            }
        }
        defaults.set(0, forKey: "daySwitchHour")

        let container = try ModelContainer(
            for: Habit.self,
            HabitEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let day = localDate(year: 2026, month: 12, day: 29)
        let habit = Habit(name: "Water", frequency: .daily, dailyTarget: 2)
        context.insert(habit)

        #expect(NotificationService.completeHabit(habitId: UUID(), at: day, context: context) == nil)
        #expect(NotificationService.completeHabit(habitId: habit.id, at: day, context: context) != nil)
        #expect(habit.completionCount(on: day) == 1)
        #expect(!habit.isCompletedOn(date: day))

        #expect(NotificationService.completeHabit(habitId: habit.id, at: day, context: context) != nil)
        #expect(habit.completionCount(on: day) == 2)
        #expect(habit.isCompletedOn(date: day))

        #expect(NotificationService.completeHabit(habitId: habit.id, at: day, context: context) == nil)
        #expect(habit.completionCount(on: day) == 2)
        #expect(habit.isCompletedOn(date: day))

        let reloadedContext = ModelContext(container)
        let reloaded = try #require(try reloadedContext.fetch(FetchDescriptor<Habit>()).first)
        #expect(reloaded.completionCount(on: day) == 2)
        #expect(reloaded.isCompletedOn(date: day))
    }

    @Test @MainActor func markDoneCompletesWeeklyHabitOnceAndNeverUndoesCompletion() throws {
        let defaults = UserDefaults.standard
        let previousSwitchHour = defaults.object(forKey: "daySwitchHour")
        defer {
            if let previousSwitchHour {
                defaults.set(previousSwitchHour, forKey: "daySwitchHour")
            } else {
                defaults.removeObject(forKey: "daySwitchHour")
            }
        }
        defaults.set(0, forKey: "daySwitchHour")

        let container = try ModelContainer(
            for: Habit.self,
            HabitEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let day = localDate(year: 2026, month: 12, day: 29)
        let habit = Habit(name: "Workout", frequency: .weekly, targetPerWeek: 4)
        context.insert(habit)

        #expect(NotificationService.completeHabit(habitId: habit.id, at: day, context: context) != nil)
        #expect(habit.completionCount(on: day) == 1)
        #expect(habit.isCompletedOn(date: day))

        #expect(NotificationService.completeHabit(habitId: habit.id, at: day, context: context) == nil)
        #expect(habit.completionCount(on: day) == 1)
        #expect(habit.isCompletedOn(date: day))
    }

    @Test @MainActor func markDoneUsesEffectiveDayBoundary() throws {
        let defaults = UserDefaults.standard
        let previousSwitchHour = defaults.object(forKey: "daySwitchHour")
        defer {
            if let previousSwitchHour {
                defaults.set(previousSwitchHour, forKey: "daySwitchHour")
            } else {
                defaults.removeObject(forKey: "daySwitchHour")
            }
        }
        defaults.set(3, forKey: "daySwitchHour")

        let container = try ModelContainer(
            for: Habit.self,
            HabitEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let habit = Habit(name: "Read", frequency: .daily, dailyTarget: 2)
        context.insert(habit)

        let beforeBoundary = localDate(year: 2026, month: 12, day: 30, hour: 2)
        let afterBoundary = localDate(year: 2026, month: 12, day: 30, hour: 4)

        #expect(NotificationService.completeHabit(habitId: habit.id, at: beforeBoundary, context: context) != nil)
        #expect(habit.completionCount(on: localDate(year: 2026, month: 12, day: 29)) == 1)
        #expect(habit.completionCount(on: localDate(year: 2026, month: 12, day: 30)) == 0)

        #expect(NotificationService.completeHabit(habitId: habit.id, at: afterBoundary, context: context) != nil)
        #expect(habit.completionCount(on: localDate(year: 2026, month: 12, day: 29)) == 1)
        #expect(habit.completionCount(on: localDate(year: 2026, month: 12, day: 30)) == 1)
        #expect(!habit.isCompletedOn(date: localDate(year: 2026, month: 12, day: 30)))
    }

    @MainActor
    private func localDate(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        let calendar = Calendar.current
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test @MainActor func importPromptsForNotificationPermissionOnlyWhenRemindersNeedIt() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: NotificationService.notificationsEnabledKey)
        defer {
            if let previous {
                defaults.set(previous, forKey: NotificationService.notificationsEnabledKey)
            } else {
                defaults.removeObject(forKey: NotificationService.notificationsEnabledKey)
            }
        }

        let reminderHabit = Habit(name: "With reminder", reminderEnabled: true)
        let plainHabit = Habit(name: "No reminder", reminderEnabled: false)

        defaults.set(true, forKey: NotificationService.notificationsEnabledKey)
        #expect(NotificationService.shouldRequestNotificationPermissionOnImport(
            habits: [reminderHabit],
            authorizationStatus: .notDetermined
        ))
        #expect(NotificationService.shouldRequestNotificationPermissionOnImport(
            habits: [plainHabit, reminderHabit],
            authorizationStatus: .notDetermined
        ))
        #expect(!NotificationService.shouldRequestNotificationPermissionOnImport(
            habits: [plainHabit],
            authorizationStatus: .notDetermined
        ))
        #expect(!NotificationService.shouldRequestNotificationPermissionOnImport(
            habits: [reminderHabit],
            authorizationStatus: .denied
        ))
        #expect(!NotificationService.shouldRequestNotificationPermissionOnImport(
            habits: [reminderHabit],
            authorizationStatus: .authorized
        ))

        defaults.set(false, forKey: NotificationService.notificationsEnabledKey)
        #expect(!NotificationService.shouldRequestNotificationPermissionOnImport(
            habits: [reminderHabit],
            authorizationStatus: .notDetermined
        ))
    }
}

@Suite(.serialized)
struct NotificationInboxTests {

    @Test @MainActor func sameDeliveryObservedTwiceIsDeduplicatedAndTappedDeliveryIsMarkedRead() {
        let (inbox, defaults, suiteName) = makeInbox()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let habitId = UUID()
        let identifier = "\(habitId.uuidString)-single-0"
        let deliveredAt = Date(timeIntervalSince1970: 1_800_000_000)

        let delivered = inbox.record(
            identifier: identifier,
            habitId: habitId,
            title: "Time for Hydrate",
            body: "Don't break the chain!",
            deliveredAt: deliveredAt
        )
        let tapped = inbox.record(
            identifier: identifier,
            habitId: habitId,
            title: "Time for Hydrate",
            body: "Don't break the chain!",
            deliveredAt: deliveredAt.addingTimeInterval(2),
            markRead: true,
            readAt: deliveredAt.addingTimeInterval(30)
        )

        #expect(tapped.id == delivered.id)
        #expect(inbox.records.count == 1)
        #expect(tapped.isRead)
        #expect(tapped.readAt == deliveredAt.addingTimeInterval(30))
        #expect(inbox.unreadCount == 0)
    }

    @Test @MainActor func repeatingReminderOnLaterDayCreatesNewHistoryEntry() {
        let (inbox, defaults, suiteName) = makeInbox()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let habitId = UUID()
        let identifier = "\(habitId.uuidString)-single-0"
        let deliveredAt = Date(timeIntervalSince1970: 1_800_000_000)

        inbox.record(
            identifier: identifier,
            habitId: habitId,
            title: "Time for Hydrate",
            body: "First delivery",
            deliveredAt: deliveredAt
        )
        inbox.record(
            identifier: identifier,
            habitId: habitId,
            title: "Time for Hydrate",
            body: "Next day delivery",
            deliveredAt: deliveredAt.addingTimeInterval(86_400)
        )
        inbox.record(
            identifier: "\(habitId.uuidString)-periodic-0",
            habitId: habitId,
            title: "Reminder: Hydrate",
            body: "Different reminder",
            deliveredAt: deliveredAt.addingTimeInterval(86_400)
        )

        #expect(inbox.records.count == 3)
        #expect(inbox.unreadCount == 3)
        #expect(inbox.records.first?.title == "Time for Hydrate" || inbox.records.first?.title == "Reminder: Hydrate")
        #expect(inbox.records.map(\.title).filter { $0 == "Time for Hydrate" }.count == 2)
    }

    @Test @MainActor func historyPersistsUnreadStateAcrossLaunches() {
        let (inbox, defaults, suiteName) = makeInbox()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let first = inbox.record(
            identifier: "event-1",
            habitId: nil,
            title: "First",
            body: "Body",
            deliveredAt: base
        )
        inbox.record(
            identifier: "event-2",
            habitId: nil,
            title: "Second",
            body: "Body",
            deliveredAt: base.addingTimeInterval(60)
        )
        inbox.markRead(id: first.id, at: base.addingTimeInterval(90))

        let reloaded = NotificationInbox(defaults: defaults)
        #expect(reloaded.records == inbox.records)
        #expect(reloaded.unreadCount == 1)

        let markAllDate = base.addingTimeInterval(120)
        reloaded.markAllRead(at: markAllDate)
        let afterMarkAll = NotificationInbox(defaults: defaults)
        #expect(afterMarkAll.unreadCount == 0)
        #expect(afterMarkAll.records.first { $0.id == first.id }?.readAt == base.addingTimeInterval(90))
        #expect(afterMarkAll.records.first { $0.title == "Second" }?.readAt == markAllDate)

        afterMarkAll.removeAll()
        #expect(NotificationInbox(defaults: defaults).records.isEmpty)
    }

    @Test @MainActor func mergingRestoredHistoryPreservesExistingReadStateAndDeduplicates() {
        let (inbox, defaults, suiteName) = makeInbox()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let habitId = UUID()
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let identifier = "\(habitId.uuidString)-single-0"
        let existing = inbox.record(
            identifier: identifier,
            habitId: habitId,
            title: "Hydrate",
            body: "Body",
            deliveredAt: base
        )
        let readAt = base.addingTimeInterval(30)
        inbox.markRead(id: existing.id, at: readAt)

        let sameIdUnread = NotificationRecord(
            id: existing.id,
            notificationIdentifier: identifier,
            habitId: habitId,
            title: "Hydrate",
            body: "Body",
            deliveredAt: base,
            readAt: nil
        )
        let nearbyDuplicate = NotificationRecord(
            id: UUID(),
            notificationIdentifier: identifier,
            habitId: habitId,
            title: "Hydrate",
            body: "Body",
            deliveredAt: base.addingTimeInterval(2),
            readAt: base.addingTimeInterval(40)
        )
        let imported = NotificationRecord(
            id: UUID(),
            notificationIdentifier: "deleted-habit-single-0",
            habitId: nil,
            title: "Earlier reminder",
            body: "Body",
            deliveredAt: base.addingTimeInterval(-120),
            readAt: nil
        )

        inbox.merge([sameIdUnread, nearbyDuplicate, imported])

        #expect(inbox.records.count == 2)
        #expect(inbox.records.first { $0.id == existing.id }?.readAt == readAt)
        #expect(inbox.records.contains { $0.notificationIdentifier == "deleted-habit-single-0" })
        #expect(NotificationInbox(defaults: defaults).records == inbox.records)
    }

    @Test @MainActor func recentHistoryIsCappedAndSortedNewestFirst() {
        let (inbox, defaults, suiteName) = makeInbox()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let base = Date(timeIntervalSince1970: 1_800_000_000)
        for index in 0..<(NotificationInbox.maxRecords + 5) {
            inbox.record(
                identifier: "event-\(index)",
                habitId: nil,
                title: "Title \(index)",
                body: "Body",
                deliveredAt: base.addingTimeInterval(Double(index))
            )
        }

        #expect(inbox.records.count == NotificationInbox.maxRecords)
        #expect(inbox.records.first?.title == "Title \(NotificationInbox.maxRecords + 4)")
        #expect(inbox.records.last?.title == "Title 5")
        #expect(NotificationInbox(defaults: defaults).records.count == NotificationInbox.maxRecords)
    }

    @Test @MainActor func deliveriesMoreThanOneMinuteApartAreNotDeduplicated() {
        let (inbox, defaults, suiteName) = makeInbox()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let base = Date(timeIntervalSince1970: 1_800_000_000)
        inbox.record(
            identifier: "same-request",
            habitId: nil,
            title: "Reminder",
            body: "Body",
            deliveredAt: base
        )
        inbox.record(
            identifier: "same-request",
            habitId: nil,
            title: "Reminder",
            body: "Body",
            deliveredAt: base.addingTimeInterval(61)
        )

        #expect(inbox.records.count == 2)
    }

    @MainActor
    private func makeInbox() -> (NotificationInbox, UserDefaults, String) {
        let suiteName = "NotificationInboxTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return (NotificationInbox(defaults: defaults), defaults, suiteName)
    }
}

//
//  NotificationServiceTests.swift
//  TallyTests
//

import Testing
import Foundation
import UserNotifications
@testable import Tally

@Suite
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

    @Test @MainActor func disabledReminderSettingPreventsScheduling() async {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: NotificationService.notificationsEnabledKey)
        defer {
            if let previous {
                defaults.set(previous, forKey: NotificationService.notificationsEnabledKey)
            } else {
                defaults.removeObject(forKey: NotificationService.notificationsEnabledKey)
            }
            NotificationService.shared.cancelAllReminders()
        }

        NotificationService.shared.cancelAllReminders()
        defaults.set(false, forKey: NotificationService.notificationsEnabledKey)
        let habit = Habit(name: "Reminder Test", reminderTime: Date(), reminderEnabled: true, reminderType: .single)
        NotificationService.shared.scheduleSmartReminders(for: [habit])
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        #expect(pending.isEmpty)
    }
}

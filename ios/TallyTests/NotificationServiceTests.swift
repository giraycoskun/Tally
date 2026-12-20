//
//  NotificationServiceTests.swift
//  TallyTests
//

import Testing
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
}

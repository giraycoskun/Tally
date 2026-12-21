//
//  NotificationService.swift
//  Tally
//

import Foundation
import UserNotifications
import SwiftData

class NotificationService {
    static let shared = NotificationService()
    
    private init() {}

    static let notificationsEnabledKey = "notificationsEnabled"

    static var isRemindersEnabled: Bool {
        UserDefaults.standard.object(forKey: notificationsEnabledKey) as? Bool ?? true
    }
    
    @discardableResult
    func requestPermission() async -> Bool {
        do {
            let granted = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .badge, .sound])
            return granted
        } catch {
            print("Notification permission error: \(error)")
            return false
        }
    }
    
    struct PlannedReminder: Equatable {
        enum Kind: Equatable {
            case single
            case periodic(isFirst: Bool)
        }

        let identifier: String
        let dateComponents: DateComponents
        let repeats: Bool
        let kind: Kind
    }

    func scheduleReminder(for habit: Habit) {
        guard Self.isRemindersEnabled else {
            cancelReminder(for: habit)
            return
        }
        guard habit.reminderEnabled else {
            cancelReminder(for: habit)
            return
        }
        
        cancelReminder(for: habit)

        for planned in Self.plannedReminders(for: habit, now: DateService.now()) {
            let content = UNMutableNotificationContent()
            switch planned.kind {
            case .single:
                content.title = "Time for \(habit.name)"
                content.body = getSmartMessage(for: habit)
                content.sound = .default
                content.badge = 1
            case .periodic(let isFirst):
                content.title = "Reminder: \(habit.name)"
                content.body = getPeriodicMessage(for: habit, isFirst: isFirst)
                content.sound = .default
            }
            let trigger = UNCalendarNotificationTrigger(dateMatching: planned.dateComponents, repeats: planned.repeats)
            let request = UNNotificationRequest(identifier: planned.identifier, content: content, trigger: trigger)
            UNUserNotificationCenter.current().add(request) { error in
                if let error = error {
                    print("Failed to schedule notification: \(error)")
                }
            }
        }
    }

    func syncReminderState(for habit: Habit) {
        guard Self.isRemindersEnabled else {
            cancelReminder(for: habit)
            return
        }
        guard habit.reminderEnabled else {
            cancelReminder(for: habit)
            return
        }

        scheduleReminder(for: habit)
    }

    static func plannedReminders(for habit: Habit, now: Date = DateService.now()) -> [PlannedReminder] {
        guard isRemindersEnabled, habit.reminderEnabled else { return [] }
        let calendar = Calendar.current
        let today = DateService.shared.startOfEffectiveDay(for: now)

        if habit.isCompletedOn(date: now) {
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: today) else { return [] }
            let dayComponents = calendar.dateComponents([.year, .month, .day], from: nextDay)
            if habit.reminderType == .periodic {
                guard let startTime = habit.periodicStartTime,
                      let endTime = habit.periodicEndTime else { return [] }
                let startHour = calendar.component(.hour, from: startTime)
                let startMinute = calendar.component(.minute, from: startTime)
                let endHour = calendar.component(.hour, from: endTime)
                let reminderHours = periodicReminderHours(
                    startHour: startHour,
                    endHour: endHour,
                    intervalHours: habit.periodicIntervalHours
                )
                return reminderHours.enumerated().map { index, currentHour in
                    var components = dayComponents
                    components.hour = currentHour
                    components.minute = startMinute
                    return PlannedReminder(
                        identifier: "\(habit.id.uuidString)-periodic-\(index)",
                        dateComponents: components,
                        repeats: false,
                        kind: .periodic(isFirst: index == 0)
                    )
                }
            }
            return habit.effectiveReminderTimes.enumerated().map { index, reminderTime in
                let timeComponents = calendar.dateComponents([.hour, .minute], from: reminderTime)
                var components = dayComponents
                components.hour = timeComponents.hour
                components.minute = timeComponents.minute
                return PlannedReminder(
                    identifier: "\(habit.id.uuidString)-single-\(index)",
                    dateComponents: components,
                    repeats: false,
                    kind: .single
                )
            }
        }

        if habit.reminderType == .periodic {
            guard let startTime = habit.periodicStartTime,
                  let endTime = habit.periodicEndTime else { return [] }
            let startHour = calendar.component(.hour, from: startTime)
            let startMinute = calendar.component(.minute, from: startTime)
            let endHour = calendar.component(.hour, from: endTime)
            let reminderHours = periodicReminderHours(
                startHour: startHour,
                endHour: endHour,
                intervalHours: habit.periodicIntervalHours
            )
            return reminderHours.enumerated().map { index, currentHour in
                var components = DateComponents()
                components.hour = currentHour
                components.minute = startMinute
                return PlannedReminder(
                    identifier: "\(habit.id.uuidString)-periodic-\(index)",
                    dateComponents: components,
                    repeats: true,
                    kind: .periodic(isFirst: index == 0)
                )
            }
        }

        return habit.effectiveReminderTimes.enumerated().map { index, reminderTime in
            let components = calendar.dateComponents([.hour, .minute], from: reminderTime)
            return PlannedReminder(
                identifier: "\(habit.id.uuidString)-single-\(index)",
                dateComponents: components,
                repeats: true,
                kind: .single
            )
        }
    }

    static func periodicReminderHours(startHour: Int, endHour: Int, intervalHours: Int) -> [Int] {
        guard startHour <= endHour else { return [] }
        let interval = max(intervalHours, 1)
        var hours: [Int] = []
        var currentHour = startHour
        while currentHour <= endHour {
            hours.append(currentHour)
            currentHour += interval
        }
        return hours
    }
    
    func cancelReminder(for habit: Habit) {
        cancelReminder(forHabitId: habit.id)
    }

    func cancelReminder(forHabitId habitId: UUID) {
        let center = UNUserNotificationCenter.current()
        let habitIdString = habitId.uuidString
        
        // Cancel known identifiers immediately, then sweep pending/delivered
        // requests to catch older or user-expanded reminder counts.
        var identifiers: [String] = [habitIdString]
        for i in 0..<24 {
            identifiers.append("\(habitIdString)-single-\(i)")
            identifiers.append("\(habitIdString)-periodic-\(i)")
        }

        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)

        center.getPendingNotificationRequests { requests in
            let matchingIds = requests
                .map(\.identifier)
                .filter { $0 == habitIdString || $0.hasPrefix("\(habitIdString)-") }

            if !matchingIds.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: matchingIds)
            }
        }

        center.getDeliveredNotifications { notifications in
            let matchingIds = notifications
                .map(\.request.identifier)
                .filter { $0 == habitIdString || $0.hasPrefix("\(habitIdString)-") }

            if !matchingIds.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: matchingIds)
            }
        }
    }
    
    func cancelAllReminders() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }
    
    private func getSmartMessage(for habit: Habit) -> String {
        let streak = habit.currentStreak
        let completionRate = habit.completionRate
        
        if streak >= 7 {
            return "🔥 \(streak) day streak! Keep the momentum going!"
        } else if streak >= 3 {
            return "Great progress! You're on a \(streak) day streak."
        } else if streak == 0 && completionRate > 50 {
            return "Start a new streak today! You've been doing great overall."
        } else if completionRate < 30 {
            return "Small steps lead to big changes. Let's do this!"
        } else {
            return "Don't break the chain! Complete your habit today."
        }
    }
    
    private func getPeriodicMessage(for habit: Habit, isFirst: Bool) -> String {
        if habit.isCompletedOn(date: DateService.now()) {
            return "Great job completing \(habit.name) today! 🎉"
        } else if isFirst {
            return "Start your day right! Time for \(habit.name)."
        } else {
            return "Quick check: Have you done \(habit.name) yet?"
        }
    }
    
    func scheduleSmartReminders(for habits: [Habit]) {
        guard Self.isRemindersEnabled else {
            cancelAllReminders()
            return
        }
        for habit in habits {
            syncReminderState(for: habit)
        }
    }
}

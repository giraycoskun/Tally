//
//  NotificationService.swift
//  Tally
//

import Foundation
import UserNotifications
import SwiftData

class NotificationService: NSObject {
    static let shared = NotificationService()
    static let habitIdUserInfoKey = "habitId"
    static let maxScheduledRemindersPerHabit = 64
    static let reminderCategoryIdentifier = "TALLY_HABIT_REMINDER"
    static let markDoneActionIdentifier = "TALLY_MARK_DONE"

    private var modelContext: ModelContext?

    static var reminderCategory: UNNotificationCategory {
        let markDone = UNNotificationAction(
            identifier: markDoneActionIdentifier,
            title: "Mark Done",
            options: []
        )
        return UNNotificationCategory(
            identifier: reminderCategoryIdentifier,
            actions: [markDone],
            intentIdentifiers: [],
            options: []
        )
    }

    private override init() {
        super.init()
    }

    func configure(modelContext: ModelContext) {
        self.modelContext = modelContext
        UNUserNotificationCenter.current().setNotificationCategories([Self.reminderCategory])
    }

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
        
        removePendingReminders(for: habit)

        let plannedReminders = Self.plannedReminders(for: habit, now: DateService.now())
            .prefix(Self.maxScheduledRemindersPerHabit)
        for planned in plannedReminders {
            let content = UNMutableNotificationContent()
            content.userInfo = [Self.habitIdUserInfoKey: habit.id.uuidString]
            content.categoryIdentifier = Self.reminderCategoryIdentifier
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
        let identifiers = Self.notificationIdentifiers(forHabitId: habitId)

        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    private func removePendingReminders(for habit: Habit) {
        let identifiers = Self.notificationIdentifiers(forHabitId: habit.id)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    private static func notificationIdentifiers(forHabitId habitId: UUID) -> [String] {
        let habitIdString = habitId.uuidString
        var identifiers: [String] = [habitIdString]
        for index in 0..<maxScheduledRemindersPerHabit {
            identifiers.append("\(habitIdString)-single-\(index)")
            identifiers.append("\(habitIdString)-periodic-\(index)")
        }
        return identifiers
    }
    
    func cancelAllReminders() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }

    func resetAllNotifications() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        center.setBadgeCount(0) { _ in }
        NotificationInbox.shared.removeAll()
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
    
    static func shouldRequestNotificationPermissionOnImport(
        habits: [Habit],
        authorizationStatus: UNAuthorizationStatus
    ) -> Bool {
        isRemindersEnabled &&
            authorizationStatus == .notDetermined &&
            habits.contains { $0.reminderEnabled }
    }

    func restoreRemindersAfterImport(for habits: [Habit]) async {
        let status = await authorizationStatus()
        if Self.shouldRequestNotificationPermissionOnImport(habits: habits, authorizationStatus: status) {
            _ = await requestPermission()
        }
        scheduleSmartReminders(for: habits)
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

    func authorizationStatus() async -> UNAuthorizationStatus {
        let settings = await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                continuation.resume(returning: settings)
            }
        }
        return settings.authorizationStatus
    }

    func syncDeliveredNotifications() async {
        let delivered = await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getDeliveredNotifications { notifications in
                continuation.resume(returning: notifications)
            }
        }
        for notification in delivered {
            recordNotification(notification)
        }
    }

    func clearAppIconBadge() {
        UNUserNotificationCenter.current().setBadgeCount(0) { _ in }
    }

    @discardableResult
    func recordNotification(
        _ notification: UNNotification,
        markRead: Bool = false,
        readAt: Date = Date()
    ) -> NotificationRecord {
        let request = notification.request
        return NotificationInbox.shared.record(
            identifier: request.identifier,
            habitId: Self.habitId(from: notification),
            title: request.content.title,
            body: request.content.body,
            deliveredAt: notification.date,
            markRead: markRead,
            readAt: readAt
        )
    }

    static func habitId(from notification: UNNotification) -> UUID? {
        if let rawHabitId = notification.request.content.userInfo[habitIdUserInfoKey] as? String,
           let habitId = UUID(uuidString: rawHabitId) {
            return habitId
        }
        return habitId(fromNotificationIdentifier: notification.request.identifier)
    }

    static func habitId(fromNotificationIdentifier identifier: String) -> UUID? {
        guard identifier.count >= 36 else { return nil }
        return UUID(uuidString: String(identifier.prefix(36)))
    }

    @discardableResult
    static func completeHabit(habitId: UUID, at date: Date, context: ModelContext) -> Habit? {
        let descriptor = FetchDescriptor<Habit>()
        guard let habit = try? context.fetch(descriptor).first(where: { $0.id == habitId }),
              habit.completeOnce(for: date, context: context) else {
            return nil
        }
        try? context.save()
        return habit
    }

    @discardableResult
    func markHabitDone(habitId: UUID, at date: Date = DateService.now()) -> Bool {
        guard let modelContext,
              let habit = Self.completeHabit(habitId: habitId, at: date, context: modelContext) else {
            return false
        }
        syncReminderState(for: habit)
        WidgetSnapshotPublisher.publish(context: modelContext)
        return true
    }
}

extension NotificationService: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        recordNotification(notification)
        return [.banner, .list, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let didOpenNotification = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        let didMarkDone = response.actionIdentifier == Self.markDoneActionIdentifier
        recordNotification(response.notification, markRead: didOpenNotification || didMarkDone)

        if didMarkDone {
            if let habitId = Self.habitId(from: response.notification) {
                markHabitDone(habitId: habitId, at: DateService.now())
            }
            return
        }

        guard didOpenNotification else { return }

        if let habitId = Self.habitId(from: response.notification) {
            AppRouter.shared.openHabit(id: habitId)
        } else {
            AppRouter.shared.openNotifications()
        }
    }
}

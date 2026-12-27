//
//  NotificationsView.swift
//  Tally
//

import SwiftUI
import SwiftData
import UserNotifications
import UIKit

struct NotificationsView: View {
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var inbox: NotificationInbox
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @AppStorage("selectedTheme") private var selectedThemeRaw: String = ThemeColor.purple.rawValue
    @AppStorage("notificationsEnabled") private var remindersEnabled = true
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var authorizationStatus: UNAuthorizationStatus = .notDetermined

    private var theme: ThemeColor {
        ThemeColor(rawValue: selectedThemeRaw) ?? .purple
    }

    private var hasReminderHabits: Bool {
        habits.contains { $0.reminderEnabled }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.surfaceBackground
                    .ignoresSafeArea()

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if let configuration = statusConfiguration {
                            statusCard(configuration)
                        }

                        if inbox.records.isEmpty {
                            emptyState
                        } else {
                            historyList
                        }

                        historyFootnote
                    }
                    .padding()
                }
            }
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(theme.darkColor, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Mark All Read") {
                        inbox.markAllRead()
                    }
                    .disabled(inbox.unreadCount == 0)
                    .accessibilityIdentifier("markAllReadButton")
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await refreshAuthorizationStatus()
            await NotificationService.shared.syncDeliveredNotifications()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task {
                    await refreshAuthorizationStatus()
                    await NotificationService.shared.syncDeliveredNotifications()
                }
            }
        }
    }

    private var statusConfiguration: NotificationStatusConfiguration? {
        if !remindersEnabled {
            return NotificationStatusConfiguration(
                icon: "bell.slash.fill",
                title: "Reminders are off",
                message: "Turn on Enable Reminders in Settings to schedule habit alerts.",
                actionTitle: "Open Settings",
                action: .showSettingsTab
            )
        }

        switch authorizationStatus {
        case .denied:
            return NotificationStatusConfiguration(
                icon: "bell.slash.fill",
                title: "Notifications are blocked",
                message: "iOS is blocking Tally notifications. Allow them in Settings so reminders can reach you.",
                actionTitle: "Open iOS Settings",
                action: .openSystemSettings
            )
        case .notDetermined where hasReminderHabits:
            return NotificationStatusConfiguration(
                icon: "bell.badge.fill",
                title: "Turn on notifications",
                message: "Allow notifications so Tally can alert you when it's time for a habit.",
                actionTitle: "Allow Notifications",
                action: .requestPermission
            )
        default:
            return nil
        }
    }

    private func statusCard(_ configuration: NotificationStatusConfiguration) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: configuration.icon)
                    .font(.title3)
                    .foregroundColor(theme.accentColor)
                    .frame(width: 40, height: 40)
                    .background(theme.primaryColor.opacity(0.22))
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 4) {
                    Text(configuration.title)
                        .font(.headline)
                        .foregroundColor(.white)
                    Text(configuration.message)
                        .font(.footnote)
                        .foregroundColor(theme.lightColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button(configuration.actionTitle) {
                handleStatusAction(configuration.action)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(theme.primaryColor)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityIdentifier("notificationsStatusAction")
        }
        .padding(16)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(theme.accentColor.opacity(0.45), lineWidth: 1)
        )
        .accessibilityIdentifier("notificationsStatusCard")
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(theme.primaryColor.opacity(0.2))
                    .frame(width: 84, height: 84)
                Image(systemName: "bell")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundColor(theme.accentColor)
            }

            Text("No reminders yet")
                .font(.title3.weight(.bold))
                .foregroundColor(.white)

            Text(emptyStateMessage)
                .font(.subheadline)
                .foregroundColor(theme.lightColor)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 24)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("notificationsEmptyState")
    }

    private var emptyStateMessage: String {
        if !remindersEnabled {
            return "Reminders are turned off. Enable them in Settings, then alerts you receive will appear here."
        }
        if !hasReminderHabits {
            return "Turn on a reminder for a habit. Notifications Tally delivers will be saved here."
        }
        switch authorizationStatus {
        case .denied:
            return "Allow notifications in iOS Settings so reminders can reach this page."
        case .notDetermined:
            return "Allow notifications to start receiving reminders in Tally."
        default:
            return "When a habit reminder fires or you open one, it will appear here."
        }
    }

    @ViewBuilder
    private var historyList: some View {
        ForEach(notificationGroups) { group in
            VStack(alignment: .leading, spacing: 10) {
                Text(group.title)
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding(.leading, 4)

                ForEach(group.records) { record in
                    NotificationHistoryRow(
                        record: record,
                        habit: habit(for: record),
                        theme: theme
                    ) {
                        open(record)
                    }
                }
            }
        }
    }

    private var historyFootnote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
            Text("History is stored on this device and only includes reminders iOS has delivered or that you opened. Focus modes and notification settings can silence alerts.")
        }
        .font(.caption)
        .foregroundColor(theme.lightColor)
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }

    private var notificationGroups: [NotificationDayGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: inbox.records) { record in
            calendar.startOfDay(for: record.deliveredAt)
        }
        return grouped.keys.sorted(by: >).map { day in
            NotificationDayGroup(
                date: day,
                records: grouped[day, default: []].sorted { $0.deliveredAt > $1.deliveredAt },
                title: dayTitle(for: day)
            )
        }
    }

    private func dayTitle(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "Today"
        }
        if calendar.isDateInYesterday(date) {
            return "Yesterday"
        }
        return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private func habit(for record: NotificationRecord) -> Habit? {
        guard let habitId = record.habitId else { return nil }
        return habits.first { $0.id == habitId }
    }

    private func open(_ record: NotificationRecord) {
        inbox.markRead(id: record.id)
        if let habit = habit(for: record) {
            router.openHabit(id: habit.id)
        }
    }

    private func refreshAuthorizationStatus() async {
        authorizationStatus = await NotificationService.shared.authorizationStatus()
    }

    private func handleStatusAction(_ action: NotificationStatusAction) {
        switch action {
        case .requestPermission:
            Task {
                let granted = await NotificationService.shared.requestPermission()
                await refreshAuthorizationStatus()
                if granted {
                    NotificationService.shared.scheduleSmartReminders(for: habits)
                }
            }
        case .openSystemSettings:
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                openURL(url)
            }
        case .showSettingsTab:
            router.selectedTab = .settings
        }
    }
}

private struct NotificationDayGroup: Identifiable {
    let date: Date
    let records: [NotificationRecord]
    let title: String

    var id: Date { date }
}

private struct NotificationStatusConfiguration {
    let icon: String
    let title: String
    let message: String
    let actionTitle: String
    let action: NotificationStatusAction
}

private enum NotificationStatusAction {
    case requestPermission
    case openSystemSettings
    case showSettingsTab
}

private struct NotificationHistoryRow: View {
    let record: NotificationRecord
    let habit: Habit?
    let theme: ThemeColor
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill((habit?.color ?? theme.primaryColor).opacity(0.2))
                    Image(systemName: habit?.icon ?? "bell.fill")
                        .font(.headline)
                        .foregroundColor(habit?.color ?? theme.accentColor)
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(record.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Text(record.deliveredAt, style: .time)
                            .font(.caption2)
                            .foregroundColor(theme.lightColor)
                    }

                    Text(record.body)
                        .font(.footnote)
                        .foregroundColor(theme.lightColor)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        Image(systemName: habit == nil ? "minus.circle" : "arrow.up.right.circle")
                            .font(.caption2)
                        Text(habit.map { "Open \($0.name)" } ?? "Habit removed")
                            .font(.caption2.weight(.medium))
                        Spacer(minLength: 4)
                        if !record.isRead {
                            Text("New")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(theme.darkColor)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(theme.accentColor)
                                .clipShape(Capsule())
                        }
                    }
                    .foregroundColor(theme.lightColor)
                }
            }
            .padding(14)
            .background(record.isRead ? theme.cardBackground : theme.mediumColor)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(record.isRead ? Color.clear : theme.accentColor.opacity(0.55), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("notificationRow-\(record.id.uuidString)")
        .accessibilityValue(record.isRead ? "Read" : "Unread")
        .accessibilityHint(habit.map { "Opens \($0.name)" } ?? "Marks this reminder as read")
    }
}

#Preview {
    NotificationsView()
        .environmentObject(AppRouter())
        .environmentObject(NotificationInbox(defaults: UserDefaults(suiteName: "NotificationsPreview") ?? .standard))
        .modelContainer(for: [Habit.self, HabitEntry.self], inMemory: true)
}

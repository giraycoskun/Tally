//
//  TallyApp.swift
//  Tally
//
//  Created by Giray Coskun on 3.02.2026.
//

import Foundation
import SwiftUI
import SwiftData
import UserNotifications

@main
struct TallyApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var router = AppRouter.shared
    @StateObject private var inbox = NotificationInbox.shared
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            Habit.self,
            HabitEntry.self,
        ])
        let isUITesting = ProcessInfo.processInfo.arguments.contains("--uitesting")
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: isUITesting)

        do {
            return try ModelContainer(
                for: schema,
                configurations: [modelConfiguration]
            )
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    init() {
        NotificationService.shared.configure(modelContext: sharedModelContainer.mainContext)
        UNUserNotificationCenter.current().delegate = NotificationService.shared
    }

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(router)
                .environmentObject(inbox)
                .task {
                    await handleActivation()
                }
        }
        .modelContainer(sharedModelContainer)
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task {
                    await handleActivation()
                }
            }
        }
    }

    @MainActor
    private func handleActivation() async {
        await NotificationService.shared.syncDeliveredNotifications()
        NotificationService.shared.clearAppIconBadge()
        refreshScheduledReminders()
        await SyncService.shared.syncIfConnected(context: sharedModelContainer.mainContext)
    }

    private func refreshScheduledReminders() {
        let context = sharedModelContainer.mainContext
        if !WidgetSnapshotPublisher.reconcilePendingToggles(context: context) {
            WidgetSnapshotPublisher.publish(context: context)
        }

        let descriptor = FetchDescriptor<Habit>()
        guard let habits = try? context.fetch(descriptor) else {
            return
        }

        NotificationService.shared.scheduleSmartReminders(for: habits)
    }
}

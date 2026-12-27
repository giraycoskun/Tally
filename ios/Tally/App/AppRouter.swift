//
//  AppRouter.swift
//  Tally
//

import SwiftUI
import Combine

enum AppTab: Hashable {
    case habits
    case statistics
    case notifications
    case settings
}

struct HabitRoute: Hashable {
    let habitId: UUID
}

final class AppRouter: ObservableObject {
    static let shared = AppRouter()

    @Published var selectedTab: AppTab = .habits
    @Published var habitsPath = NavigationPath()

    func openHabit(id: UUID) {
        habitsPath = NavigationPath()
        habitsPath.append(HabitRoute(habitId: id))
        selectedTab = .habits
    }

    func openNotifications() {
        selectedTab = .notifications
    }
}

//
//  TallyWidgetToggleIntent.swift
//  TallyWidgets
//

import AppIntents
import Foundation

struct TallyWidgetToggleIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Habit"
    static let description = IntentDescription("Marks a habit complete or incomplete for today from the Tally widget.")
    static let isDiscoverable = false

    @Parameter(title: "Habit ID")
    var habitID: String

    init() {}

    init(habitID: UUID) {
        self.habitID = habitID.uuidString
    }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: habitID) else { return .result() }
        await TallyWidgetToggleService.toggle(habitID: id)
        return .result()
    }
}

/// Applies a widget tap to the shared snapshot immediately and queues the same toggle for
/// the app to replay into SwiftData on its next launch or foreground activation.
@MainActor
enum TallyWidgetToggleService {
    @discardableResult
    static func toggle(habitID: UUID, at now: Date = Date()) -> Bool {
        guard let snapshot = TallyWidgetStore.load(),
              let updated = snapshot.toggling(habitID: habitID, at: now),
              TallyWidgetStore.save(updated) else {
            return false
        }
        return true
    }
}

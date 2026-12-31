//
//  TallyTodayWidget.swift
//  TallyWidgets
//

import AppIntents
import SwiftUI
import WidgetKit

struct TallyTodayEntry: TimelineEntry {
    let date: Date
    let data: TallyWidgetData
    let layout: TallyWidgetLayout
    let isPlaceholder: Bool
}

struct TallyTodayProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TallyTodayEntry {
        Self.entry(at: Date(), snapshot: .preview(), layout: .today, isPlaceholder: true)
    }

    func snapshot(for configuration: TallyWidgetConfigurationIntent, in context: Context) async -> TallyTodayEntry {
        let snapshot: TallyWidgetSnapshot? = context.isPreview ? .preview() : TallyWidgetStore.load()
        return Self.entry(
            at: Date(),
            snapshot: snapshot,
            layout: configuration.layout,
            isPlaceholder: false
        )
    }

    func timeline(for configuration: TallyWidgetConfigurationIntent, in context: Context) async -> Timeline<TallyTodayEntry> {
        let now = Date()
        let snapshot = TallyWidgetStore.load()
        let layout = configuration.layout
        let current = Self.entry(at: now, snapshot: snapshot, layout: layout, isPlaceholder: false)
        let boundary = Self.nextDayBoundary(
            after: now,
            daySwitchHour: snapshot?.daySwitchHour ?? 0
        )
        let next = Self.entry(at: boundary, snapshot: snapshot, layout: layout, isPlaceholder: false)
        return Timeline(entries: [current, next], policy: .atEnd)
    }

    static func entry(
        at date: Date,
        snapshot: TallyWidgetSnapshot?,
        layout: TallyWidgetLayout = .today,
        isPlaceholder: Bool
    ) -> TallyTodayEntry {
        let data = snapshot?.widgetData(at: date) ?? .empty(at: date)
        return TallyTodayEntry(date: date, data: data, layout: layout, isPlaceholder: isPlaceholder)
    }

    static func nextDayBoundary(
        after now: Date,
        daySwitchHour: Int,
        calendar: Calendar = .current
    ) -> Date {
        var components = calendar.dateComponents([.year, .month, .day], from: now)
        components.hour = max(0, min(23, daySwitchHour))
        components.minute = 0
        components.second = 0
        components.nanosecond = 0
        let boundary = calendar.date(from: components) ?? now
        if boundary > now {
            return boundary
        }
        return calendar.date(byAdding: .day, value: 1, to: boundary) ?? now.addingTimeInterval(86_400)
    }
}

struct TallyTodayWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: TallyWidgetConstants.kind,
            intent: TallyWidgetConfigurationIntent.self,
            provider: TallyTodayProvider()
        ) { entry in
            TallyTodayWidgetView(entry: entry)
        }
        .configurationDisplayName("Tally Today")
        .description("See today's habit progress in a Today section layout or a square activity grid, and tap to complete a habit right from the Home Screen.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

extension TallyWidgetSnapshot {
    /// Realistic sample used for gallery previews and the placeholder layout.
    static func preview(
        at now: Date = Date(),
        themeRaw: ThemeColor = .purple,
        calendar: Calendar = .current
    ) -> TallyWidgetSnapshot {
        let effectiveDay = DateService.shared.startOfEffectiveDay(for: now, daySwitchHour: 0)
        let historyLength = TallyWidgetSnapshot.historyLength
        let windowDays = (0..<historyLength).compactMap { index in
            calendar.date(byAdding: .day, value: index - (historyLength - 1), to: effectiveDay)
        }
        let keys = windowDays.map { TallyWidgetDayKey.key(for: $0, calendar: calendar) }

        func habit(
            _ id: String,
            _ name: String,
            _ icon: String,
            _ colorHex: String,
            _ frequency: TallyWidgetHabitFrequency,
            weeklyTarget: Int = 7,
            dailyTarget: Int = 1,
            counts: [Int]
        ) -> TallyWidgetHabitSnapshot {
            let historyCounts = (0..<historyLength).map { counts[$0 % counts.count] }
            return TallyWidgetHabitSnapshot(
                id: UUID(uuidString: id) ?? UUID(),
                name: name,
                icon: icon,
                colorHex: colorHex,
                frequency: frequency,
                targetPerWeek: weeklyTarget,
                dailyTarget: dailyTarget,
                dailyCounts: historyCounts
            )
        }

        return TallyWidgetSnapshot(
            version: TallyWidgetSnapshot.currentVersion,
            generatedAt: now,
            effectiveDayKey: keys.last ?? TallyWidgetDayKey.key(for: effectiveDay, calendar: calendar),
            daySwitchHour: 0,
            themeRaw: themeRaw.rawValue,
            windowDayKeys: keys,
            habits: [
                habit("11111111-1111-1111-1111-111111111111", "Hydrate", "drop.fill", "#4FC3F7", .daily, dailyTarget: 2, counts: [2, 2, 1, 2, 2, 2, 1]),
                habit("22222222-2222-2222-2222-222222222222", "Workout", "figure.run", "#FF7043", .weekly, weeklyTarget: 4, counts: [0, 1, 1, 0, 1, 0, 1]),
                habit("33333333-3333-3333-3333-333333333333", "Read", "book.fill", "#BA68C8", .daily, counts: [1, 1, 1, 0, 1, 1, 1]),
                habit("44444444-4444-4444-4444-444444444444", "Meditate", "brain.head.profile", "#81C784", .daily, counts: [1, 1, 1, 1, 1, 1, 1]),
                habit("55555555-5555-5555-5555-555555555555", "Stretch", "figure.cooldown", "#FFB74D", .daily, counts: [0, 1, 1, 0, 1, 0, 0])
            ]
        )
    }
}

#if DEBUG
#Preview("Small", as: .systemSmall) {
    TallyTodayWidget()
} timeline: {
    TallyTodayProvider.entry(at: Date(), snapshot: .preview(), layout: .today, isPlaceholder: false)
}

#Preview("Medium", as: .systemMedium) {
    TallyTodayWidget()
} timeline: {
    TallyTodayProvider.entry(at: Date(), snapshot: .preview(), layout: .today, isPlaceholder: false)
}

#Preview("Large", as: .systemLarge) {
    TallyTodayWidget()
} timeline: {
    TallyTodayProvider.entry(at: Date(), snapshot: .preview(), layout: .today, isPlaceholder: false)
}

#Preview("Small Grid", as: .systemSmall) {
    TallyTodayWidget()
} timeline: {
    TallyTodayProvider.entry(at: Date(), snapshot: .preview(), layout: .grid, isPlaceholder: false)
}

#Preview("Medium Grid", as: .systemMedium) {
    TallyTodayWidget()
} timeline: {
    TallyTodayProvider.entry(at: Date(), snapshot: .preview(), layout: .grid, isPlaceholder: false)
}

#Preview("Large Grid", as: .systemLarge) {
    TallyTodayWidget()
} timeline: {
    TallyTodayProvider.entry(at: Date(), snapshot: .preview(), layout: .grid, isPlaceholder: false)
}
#endif

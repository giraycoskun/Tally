//
//  TallyTodayWidgetViews.swift
//  TallyWidgets
//

import AppIntents
import SwiftUI
import WidgetKit

struct TallyTodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TallyTodayEntry

    var body: some View {
        Group {
            switch entry.layout {
            case .today:
                switch family {
                case .systemMedium:
                    MediumTallyTodayView(data: entry.data)
                case .systemLarge:
                    LargeTallyTodayView(data: entry.data)
                default:
                    SmallTallyTodayView(data: entry.data)
                }
            case .grid:
                switch family {
                case .systemMedium:
                    MediumGridWidgetView(data: entry.data)
                case .systemLarge:
                    LargeGridWidgetView(data: entry.data)
                default:
                    SmallGridWidgetView(data: entry.data)
                }
            }
        }
        .containerBackground(for: .widget) {
            TallyWidgetBackground(theme: entry.data.theme)
        }
        .redacted(reason: entry.isPlaceholder ? .placeholder : [])
    }
}

struct TallyWidgetBackground: View {
    let theme: ThemeColor

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [theme.cardBackground, theme.surfaceBackground],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                gradient: Gradient(colors: [
                    theme.primaryColor.opacity(0.24),
                    theme.primaryColor.opacity(0)
                ]),
                center: .topTrailing,
                startRadius: 4,
                endRadius: 190
            )
        }
    }
}

struct SmallTallyTodayView: View {
    let data: TallyWidgetData

    var body: some View {
        Group {
            if data.totalHabits == 0 {
                SmallEmptyWidgetView(data: data)
            } else if data.hasWeeklyGoals {
                SmallTallyTodaySectionsView(data: data)
            } else {
                VStack(spacing: 0) {
                    WidgetHeader(title: "Today", trailing: shortDate(data.date), theme: data.theme)
                    Spacer(minLength: 2)
                    TodayProgressRing(data: data, diameter: 56, lineWidth: 6.5)
                    Spacer(minLength: 2)
                    WeekStripView(days: data.weekDays, theme: data.theme, height: 9)
                    Spacer(minLength: 2)
                    if let nextHabit = data.nextIncompleteHabit {
                        SmallCompleteButton(habit: nextHabit, height: 26)
                    } else {
                        SmallAllDonePill(height: 26)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SmallTallyTodaySectionsView: View {
    let data: TallyWidgetData

    private var todayActionHabit: TallyWidgetHabitData? {
        data.dailyHabits.first(where: { !$0.isCompletedToday }) ?? data.nextIncompleteHabit
    }

    var body: some View {
        VStack(spacing: 3) {
            SmallWidgetSectionCard(theme: data.theme) {
                VStack(spacing: 2) {
                    WidgetHeader(
                        title: "Today",
                        trailing: shortDate(data.date),
                        theme: data.theme,
                        compact: true
                    )
                    HStack(spacing: 5) {
                        TodayProgressRing(data: data, diameter: 31, lineWidth: 4.5)
                        if let habit = todayActionHabit {
                            SmallCompleteButton(habit: habit, height: 21, compact: true)
                        } else {
                            SmallAllDonePill(height: 21, compact: true)
                        }
                    }
                }
            }

            SmallWidgetSectionCard(theme: data.theme) {
                VStack(spacing: 2) {
                    WidgetHeader(
                        title: "This week",
                        trailing: "\(data.weeklyGoalsMet)/\(data.weeklyHabits.count) goals",
                        theme: data.theme,
                        compact: true
                    )
                    HStack(spacing: 5) {
                        WeeklyProgressRing(data: data, diameter: 31, lineWidth: 4.5)
                        VStack(spacing: 1) {
                            ForEach(Array(data.weeklyHabits.prefix(2))) { habit in
                                SmallWeeklyHabitRow(habit: habit, theme: data.theme)
                            }
                            if data.weeklyHabits.count > 2 {
                                Text("+\(data.weeklyHabits.count - 2) more")
                                    .font(.system(size: 7, weight: .medium))
                                    .foregroundStyle(data.theme.lightColor)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SmallWidgetSectionCard<Content: View>: View {
    let theme: ThemeColor
    let content: Content

    init(theme: ThemeColor, @ViewBuilder content: () -> Content) {
        self.theme = theme
        self.content = content()
    }

    var body: some View {
        content
            .padding(5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.cardBackground.opacity(0.72))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.white.opacity(0.08), lineWidth: 1)
            )
    }
}

struct SmallWeeklyHabitRow: View {
    let habit: TallyWidgetHabitData
    let theme: ThemeColor

    private var color: Color {
        Color(hex: habit.colorHex) ?? .green
    }

    private var toggleAccessibilityLabel: String {
        if habit.isCompletedToday {
            return "Mark \(habit.name) incomplete for today"
        }
        return "Complete \(habit.name) today"
    }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: habit.icon)
                .font(.system(size: 7.5, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 14, height: 14)
                .background(color.opacity(0.20), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: -1) {
                Text(habit.name)
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(habit.detailText)
                    .font(.system(size: 7, weight: .medium))
                    .foregroundStyle(habit.isGoalMet ? Color.green : theme.lightColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            .layoutPriority(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(habit.name), \(habit.detailText)")
            .accessibilityValue(habit.isCompletedToday ? "Done today" : "Not done today")

            Spacer(minLength: 1)

            Button(intent: TallyWidgetToggleIntent(habitID: habit.id)) {
                ZStack {
                    Circle()
                        .fill(habit.isCompletedToday ? color : Color.clear)
                    Circle()
                        .strokeBorder(color.opacity(habit.isCompletedToday ? 0 : 0.65), lineWidth: 1)
                    Image(systemName: "checkmark")
                        .font(.system(size: 6.5, weight: .bold))
                        .foregroundStyle(.white)
                        .opacity(habit.isCompletedToday ? 1 : 0)
                }
                .frame(width: 14, height: 14)
                .frame(width: 19, height: 17)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(toggleAccessibilityLabel)
            .accessibilityValue(habit.detailText)
        }
        .frame(height: 17)
    }
}

struct MediumTallyTodayView: View {
    let data: TallyWidgetData

    var body: some View {
        Group {
            if data.totalHabits == 0 {
                MediumEmptyWidgetView(data: data)
            } else if data.hasWeeklyGoals && data.dailyHabits.isEmpty {
                WeeklySectionCard(
                    data: data,
                    compact: true,
                    maxRows: 2
                )
            } else if data.hasWeeklyGoals {
                HStack(spacing: 8) {
                    TodaySectionCard(
                        data: data,
                        compact: true,
                        maxRows: 2,
                        showsWeekStrip: false
                    )
                    WeeklySectionCard(
                        data: data,
                        compact: true,
                        maxRows: 2
                    )
                }
            } else {
                HStack(alignment: .center, spacing: 14) {
                    VStack(spacing: 0) {
                        WidgetHeader(title: "Today", trailing: shortDate(data.date), theme: data.theme)
                        Spacer(minLength: 4)
                        TodayProgressRing(data: data, diameter: 68, lineWidth: 7)
                        Spacer(minLength: 4)
                        WeekStripView(days: data.weekDays, theme: data.theme)
                    }
                    .frame(width: 98)

                    HabitListView(data: data)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LargeTallyTodayView: View {
    let data: TallyWidgetData

    var body: some View {
        Group {
            if data.totalHabits == 0 {
                MediumEmptyWidgetView(data: data)
            } else if data.hasWeeklyGoals && data.dailyHabits.isEmpty {
                WeeklySectionCard(
                    data: data,
                    compact: false,
                    maxRows: 5
                )
            } else if data.hasWeeklyGoals {
                HStack(alignment: .top, spacing: 10) {
                    TodaySectionCard(
                        data: data,
                        compact: false,
                        maxRows: 5,
                        showsWeekStrip: true
                    )
                    WeeklySectionCard(
                        data: data,
                        compact: false,
                        maxRows: 5
                    )
                }
            } else {
                TodaySectionCard(
                    data: data,
                    compact: false,
                    maxRows: 5,
                    showsWeekStrip: true
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct WidgetSectionCard<Content: View>: View {
    let theme: ThemeColor
    let compact: Bool
    let content: Content

    init(theme: ThemeColor, compact: Bool, @ViewBuilder content: () -> Content) {
        self.theme = theme
        self.compact = compact
        self.content = content()
    }

    private var cornerRadius: CGFloat { compact ? 14 : 20 }

    var body: some View {
        content
            .padding(compact ? 7 : 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(theme.cardBackground.opacity(0.72))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(0.08), lineWidth: 1)
            )
    }
}

struct TodaySectionCard: View {
    let data: TallyWidgetData
    let compact: Bool
    let maxRows: Int
    let showsWeekStrip: Bool

    var body: some View {
        WidgetSectionCard(theme: data.theme, compact: compact) {
            VStack(spacing: compact ? 3 : 5) {
                WidgetHeader(
                    title: "Today",
                    trailing: shortDate(data.date),
                    theme: data.theme,
                    compact: compact
                )
                TodayProgressRing(
                    data: data,
                    diameter: compact ? 38 : 76,
                    lineWidth: compact ? 5 : 8
                )
                if showsWeekStrip {
                    WeekStripView(days: data.weekDays, theme: data.theme, height: compact ? 6 : 10)
                }
                HabitListView(
                    data: data,
                    habits: data.dailyHabits,
                    maxRows: maxRows,
                    compact: compact,
                    showsOverflowRow: !compact,
                    pinsToTop: true
                )
            }
        }
    }
}

struct WeeklySectionCard: View {
    let data: TallyWidgetData
    let compact: Bool
    let maxRows: Int

    private var trailingText: String {
        "\(data.weeklyGoalsMet)/\(data.weeklyHabits.count) goals"
    }

    var body: some View {
        WidgetSectionCard(theme: data.theme, compact: compact) {
            VStack(spacing: compact ? 3 : 5) {
                WidgetHeader(
                    title: "This week",
                    trailing: trailingText,
                    theme: data.theme,
                    compact: compact
                )
                WeeklyProgressRing(
                    data: data,
                    diameter: compact ? 38 : 76,
                    lineWidth: compact ? 5 : 8
                )
                if !compact {
                    WeekStripView(days: data.weeklyWeekDays, theme: data.theme, height: 10)
                }
                HabitListView(
                    data: data,
                    habits: data.weeklyHabits,
                    maxRows: maxRows,
                    compact: compact,
                    showsOverflowRow: !compact,
                    pinsToTop: true
                )
            }
        }
    }
}

struct SmallGridWidgetView: View {
    let data: TallyWidgetData

    var body: some View {
        Group {
            if data.totalHabits == 0 {
                SmallEmptyWidgetView(data: data)
            } else {
                GeometryReader { geometry in
                    let gridSide = max(0, min(geometry.size.width, geometry.size.height - 50))
                    VStack(spacing: 0) {
                        WidgetHeader(
                            title: "Activity",
                            trailing: "\(data.completedHabits)/\(data.totalHabits) today",
                            theme: data.theme
                        )
                        Spacer(minLength: 2)
                        ActivityGridView(weeks: data.activityWeeks, theme: data.theme, spacing: 2)
                            .frame(width: gridSide, height: gridSide)
                        Spacer(minLength: 2)
                        if let nextHabit = data.nextIncompleteHabit {
                            SmallCompleteButton(habit: nextHabit, height: 26)
                        } else {
                            SmallAllDonePill(height: 26)
                        }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MediumGridWidgetView: View {
    let data: TallyWidgetData

    var body: some View {
        Group {
            if data.totalHabits == 0 {
                MediumEmptyWidgetView(data: data)
            } else {
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        WidgetHeader(
                            title: "Activity",
                            trailing: "\(data.completedHabits)/\(data.totalHabits) today",
                            theme: data.theme
                        )
                        ActivityGridView(weeks: data.activityWeeks, theme: data.theme, spacing: 2.4)
                    }
                    .frame(width: 104)

                    HabitListView(data: data)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LargeGridWidgetView: View {
    let data: TallyWidgetData

    var body: some View {
        Group {
            if data.totalHabits == 0 {
                MediumEmptyWidgetView(data: data)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        WidgetHeader(
                            title: "Activity",
                            trailing: "\(data.completedHabits)/\(data.totalHabits) today",
                            theme: data.theme
                        )
                        ActivityGridView(weeks: data.activityWeeks, theme: data.theme, spacing: 3.5)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        ActivityLegend(theme: data.theme)
                    }
                    .frame(width: 160)

                    VStack(alignment: .leading, spacing: 6) {
                        WidgetHeader(
                            title: "Habits",
                            trailing: "\(data.completedHabits)/\(data.totalHabits) done",
                            theme: data.theme
                        )
                        HabitListView(
                            data: data,
                            maxRows: 8,
                            compact: false,
                            showsOverflowRow: true
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ActivityLegend: View {
    let theme: ThemeColor

    var body: some View {
        HStack(spacing: 4) {
            Text("Less")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(theme.lightColor)
            ForEach(0..<4, id: \.self) { index in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(legendColor(index: index))
                    .frame(width: 10, height: 10)
            }
            Text("More")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(theme.lightColor)
            Spacer(minLength: 0)
        }
        .accessibilityHidden(true)
    }

    private func legendColor(index: Int) -> Color {
        switch index {
        case 0: return theme.mediumColor.opacity(0.55)
        case 1: return Color.green.opacity(0.35)
        case 2: return Color.green.opacity(0.65)
        default: return Color.green
        }
    }
}

struct ActivityGridView: View {
    let weeks: [[TallyWidgetWeekDay]]
    let theme: ThemeColor
    var spacing: CGFloat = 3

    private var today: TallyWidgetWeekDay? {
        weeks.flatMap { $0 }.first(where: \.isToday)
    }

    var body: some View {
        GeometryReader { geometry in
            let columnCount = max(weeks.count, 1)
            let rowCount = max(weeks.first?.count ?? 0, 1)
            let totalSpacingX = spacing * CGFloat(columnCount - 1)
            let totalSpacingY = spacing * CGFloat(rowCount - 1)
            let availableWidth = max(geometry.size.width - totalSpacingX, 0)
            let availableHeight = max(geometry.size.height - totalSpacingY, 0)
            let cell = max(
                1,
                floor(min(
                    availableWidth / CGFloat(columnCount),
                    availableHeight / CGFloat(rowCount)
                ))
            )
            let gridWidth = cell * CGFloat(columnCount) + totalSpacingX
            let gridHeight = cell * CGFloat(rowCount) + totalSpacingY

            HStack(spacing: spacing) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                    VStack(spacing: spacing) {
                        ForEach(week) { day in
                            RoundedRectangle(cornerRadius: max(2, cell * 0.22), style: .continuous)
                                .fill(cellColor(for: day))
                                .frame(width: cell, height: cell)
                                .overlay {
                                    if day.isToday {
                                        RoundedRectangle(cornerRadius: max(2, cell * 0.22), style: .continuous)
                                            .strokeBorder(.white.opacity(0.92), lineWidth: max(1.2, cell * 0.1))
                                    }
                                }
                        }
                    }
                }
            }
            .frame(width: gridWidth, height: gridHeight)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last 7 weeks activity")
        .accessibilityValue(
            today.map { "Today: \($0.completed) of \($0.total) habits complete" } ?? "No activity yet"
        )
    }

    private func cellColor(for day: TallyWidgetWeekDay) -> Color {
        if day.isFuture {
            return theme.mediumColor.opacity(0.28)
        }
        guard day.total > 0, day.completed > 0 else {
            return theme.mediumColor.opacity(0.55)
        }
        return Color.green.opacity(0.25 + 0.75 * day.ratio)
    }
}

struct WidgetHeader: View {
    let title: String
    let trailing: String
    let theme: ThemeColor
    var compact: Bool = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(title)
                .font(.system(size: compact ? 13 : 15, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 2)
            Text(trailing)
                .font(.system(size: compact ? 10 : 11, weight: .medium))
                .foregroundStyle(theme.lightColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }
}

struct ProgressRing: View {
    let progress: Double
    let countText: String
    let caption: String
    let theme: ThemeColor
    let diameter: CGFloat
    let lineWidth: CGFloat
    let accessibilityLabel: String
    let accessibilityValue: String

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }

    private var countFontSize: CGFloat {
        switch countText.count {
        case ...4: return diameter * 0.34
        case 5: return diameter * 0.28
        default: return diameter * 0.23
        }
    }

    private var captionFontSize: CGFloat {
        max(7, min(11, diameter * 0.19))
    }

    private var progressGradient: LinearGradient {
        LinearGradient(
            colors: [theme.accentColor, theme.primaryColor, Color.green],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(theme.mediumColor.opacity(0.85), lineWidth: lineWidth)

            if clampedProgress > 0 {
                Circle()
                    .trim(from: 0, to: clampedProgress)
                    .stroke(
                        progressGradient,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
            }

            VStack(spacing: diameter < 44 ? -2 : -1) {
                Text(countText)
                    .font(.system(size: countFontSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(caption)
                    .font(.system(size: captionFontSize, weight: .medium))
                    .foregroundStyle(theme.lightColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, lineWidth + 2)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
    }
}

struct TodayProgressRing: View {
    let data: TallyWidgetData
    let diameter: CGFloat
    let lineWidth: CGFloat

    var body: some View {
        ProgressRing(
            progress: data.todayProgress,
            countText: "\(data.completedHabits)/\(data.totalHabits)",
            caption: "done",
            theme: data.theme,
            diameter: diameter,
            lineWidth: lineWidth,
            accessibilityLabel: "Today's progress",
            accessibilityValue: "\(data.completedHabits) of \(data.totalHabits) habits complete"
        )
    }
}

struct WeeklyProgressRing: View {
    let data: TallyWidgetData
    let diameter: CGFloat
    let lineWidth: CGFloat

    var body: some View {
        ProgressRing(
            progress: data.weeklyProgress,
            countText: "\(data.weeklyCompletedUnits)/\(data.weeklyTargetUnits)",
            caption: "week",
            theme: data.theme,
            diameter: diameter,
            lineWidth: lineWidth,
            accessibilityLabel: "This week's progress",
            accessibilityValue: "\(data.weeklyCompletedUnits) of \(data.weeklyTargetUnits) weekly completions, \(data.weeklyGoalsMet) of \(data.weeklyHabits.count) goals complete"
        )
    }
}

struct WeekStripView: View {
    let days: [TallyWidgetWeekDay]
    let theme: ThemeColor
    var height: CGFloat = 12

    var body: some View {
        HStack(spacing: 4) {
            ForEach(days) { day in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(cellColor(for: day))
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .overlay {
                        if day.isToday {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(.white.opacity(0.92), lineWidth: 1.5)
                        }
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last 7 days")
        .accessibilityValue(days.map(\.accessibilityText).joined(separator: ", "))
    }

    private func cellColor(for day: TallyWidgetWeekDay) -> Color {
        guard day.total > 0, day.completed > 0 else {
            return theme.mediumColor.opacity(0.9)
        }
        return blendColor(
            from: theme.mediumColor,
            to: .green,
            fraction: 0.28 + 0.72 * day.ratio
        )
    }
}

struct HabitListView: View {
    let data: TallyWidgetData
    var habits: [TallyWidgetHabitData]? = nil
    var maxRows: Int? = nil
    var compact: Bool = false
    var showsOverflowRow: Bool = true
    var pinsToTop: Bool = false

    private var sourceHabits: [TallyWidgetHabitData] {
        habits ?? data.habits
    }

    private var rowLimit: Int {
        if let maxRows { return maxRows }
        return sourceHabits.count > 4 ? 3 : 4
    }

    private var visibleHabits: [TallyWidgetHabitData] {
        Array(sourceHabits.prefix(rowLimit))
    }

    private var hiddenCount: Int {
        max(sourceHabits.count - visibleHabits.count, 0)
    }

    var body: some View {
        VStack(spacing: compact ? 1 : 2) {
            ForEach(visibleHabits) { habit in
                HabitRowView(habit: habit, theme: data.theme, compact: compact)
            }
            if hiddenCount > 0, showsOverflowRow {
                HStack(spacing: 6) {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: compact ? 9 : 11, weight: .semibold))
                    Text("+\(hiddenCount) more habit\(hiddenCount == 1 ? "" : "s")")
                        .font(.system(size: compact ? 9 : 11, weight: .medium))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(data.theme.lightColor)
                .frame(height: compact ? 14 : 18)
                .padding(.leading, 2)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(hiddenCount) more habits. Open Tally to see all.")
            }
        }
        .frame(maxHeight: .infinity, alignment: (compact || pinsToTop) ? .top : .center)
    }
}

struct HabitRowView: View {
    let habit: TallyWidgetHabitData
    let theme: ThemeColor
    var compact: Bool = false

    private var toggleAccessibilityLabel: String {
        if habit.isCompletedToday {
            return "Mark \(habit.name) incomplete for today"
        }
        if habit.frequency == .daily && habit.dailyTarget > 1 {
            return "Add one completion for \(habit.name) today"
        }
        return "Complete \(habit.name) today"
    }

    var body: some View {
        let color = Color(hex: habit.colorHex) ?? .green
        let rowHeight: CGFloat = compact ? 22 : 29
        let iconSize: CGFloat = compact ? 20 : 24
        let checkSize: CGFloat = compact ? 18 : 21

        HStack(spacing: compact ? 5 : 6) {
            Image(systemName: habit.icon)
                .font(.system(size: compact ? 9 : 11, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: iconSize, height: iconSize)
                .background(color.opacity(0.20), in: RoundedRectangle(cornerRadius: compact ? 5 : 7, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                Text(habit.name)
                    .font(.system(size: compact ? 10.5 : 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(habit.detailText)
                    .font(.system(size: compact ? 8.5 : 10.5, weight: .medium))
                    .foregroundStyle(habit.isGoalMet ? Color.green : theme.lightColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            .layoutPriority(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(habit.name), \(habit.detailText)")
            .accessibilityValue(habit.isCompletedToday ? "Done today" : "Not done today")

            Spacer(minLength: 2)

            Button(intent: TallyWidgetToggleIntent(habitID: habit.id)) {
                ZStack {
                    Circle()
                        .fill(habit.isCompletedToday ? color : Color.clear)
                    Circle()
                        .strokeBorder(color.opacity(habit.isCompletedToday ? 0 : 0.65), lineWidth: compact ? 1.2 : 1.5)
                    Image(systemName: "checkmark")
                        .font(.system(size: compact ? 8 : 10, weight: .bold))
                        .foregroundStyle(.white)
                        .opacity(habit.isCompletedToday ? 1 : 0)
                }
                .frame(width: checkSize, height: checkSize)
                .frame(width: compact ? 26 : 28, height: rowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(toggleAccessibilityLabel)
            .accessibilityValue(habit.detailText)
        }
        .frame(height: rowHeight)
    }
}

struct SmallCompleteButton: View {
    let habit: TallyWidgetHabitData
    let height: CGFloat
    var compact: Bool = false

    private var color: Color {
        Color(hex: habit.colorHex) ?? .green
    }

    private var title: String {
        if habit.frequency == .daily && habit.dailyTarget > 1 {
            return "\(habit.name) \(min(habit.todayCount, habit.dailyTarget))/\(habit.dailyTarget)"
        }
        return compact ? habit.name : "Complete \(habit.name)"
    }

    private var accessibilityTitle: String {
        if habit.frequency == .daily && habit.dailyTarget > 1 {
            return "Add one completion for \(habit.name) today"
        }
        return "Complete \(habit.name) today"
    }

    var body: some View {
        Button(intent: TallyWidgetToggleIntent(habitID: habit.id)) {
            HStack(spacing: compact ? 2 : 3) {
                Image(systemName: habit.icon)
                    .font(.system(size: compact ? 8.5 : 10, weight: .semibold))
                Text(title)
                    .font(.system(size: compact ? 9.5 : 11, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: compact ? 9 : 11, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, compact ? 4 : 6)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(color.opacity(0.26), in: RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous)
                    .strokeBorder(color.opacity(0.55), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityTitle)
    }
}

struct SmallAllDonePill: View {
    let height: CGFloat
    var compact: Bool = false

    var body: some View {
        HStack(spacing: compact ? 2 : 4) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: compact ? 9 : 11, weight: .semibold))
            Text(compact ? "All done" : "All done today")
                .font(.system(size: compact ? 9.5 : 11, weight: .semibold))
        }
        .foregroundStyle(Color.green)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("All habits complete today")
    }
}

struct SmallEmptyWidgetView: View {
    let data: TallyWidgetData

    var body: some View {
        VStack(spacing: 0) {
            WidgetHeader(title: "Today", trailing: shortDate(data.date), theme: data.theme)
            Spacer(minLength: 4)
            VStack(spacing: 5) {
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(data.theme.accentColor)
                Text("No habits yet")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Open Tally to add one")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(data.theme.lightColor)
                    .multilineTextAlignment(.center)
            }
            Spacer(minLength: 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MediumEmptyWidgetView: View {
    let data: TallyWidgetData

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetHeader(title: "Today", trailing: shortDate(data.date), theme: data.theme)
            Spacer(minLength: 8)
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(data.theme.primaryColor.opacity(0.20))
                        .frame(width: 52, height: 52)
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(data.theme.accentColor)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("No habits yet")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Open Tally to add your first habit.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(data.theme.lightColor)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private func shortDate(_ date: Date) -> String {
    date.formatted(.dateTime.weekday(.abbreviated).day())
}

private func blendColor(from: Color, to: Color, fraction: Double) -> Color {
    let clamped = min(max(fraction, 0), 1)
    let uiFrom = UIColor(from)
    let uiTo = UIColor(to)
    var fr: CGFloat = 0
    var fg: CGFloat = 0
    var fb: CGFloat = 0
    var fa: CGFloat = 0
    var tr: CGFloat = 0
    var tg: CGFloat = 0
    var tb: CGFloat = 0
    var ta: CGFloat = 0
    guard uiFrom.getRed(&fr, green: &fg, blue: &fb, alpha: &fa),
          uiTo.getRed(&tr, green: &tg, blue: &tb, alpha: &ta) else {
        return to
    }
    return Color(
        red: Double(fr + (tr - fr) * clamped),
        green: Double(fg + (tg - fg) * clamped),
        blue: Double(fb + (tb - fb) * clamped),
        opacity: Double(fa + (ta - fa) * clamped)
    )
}

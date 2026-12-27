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
            switch family {
            case .systemMedium:
                MediumTallyTodayView(data: entry.data)
            default:
                SmallTallyTodayView(data: entry.data)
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
            } else {
                VStack(spacing: 0) {
                    WidgetHeader(date: data.date, theme: data.theme)
                    Spacer(minLength: 2)
                    ProgressRing(data: data, diameter: 56, lineWidth: 6.5)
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

struct MediumTallyTodayView: View {
    let data: TallyWidgetData

    var body: some View {
        Group {
            if data.totalHabits == 0 {
                MediumEmptyWidgetView(data: data)
            } else {
                HStack(alignment: .center, spacing: 14) {
                    VStack(spacing: 0) {
                        WidgetHeader(date: data.date, theme: data.theme)
                        Spacer(minLength: 4)
                        ProgressRing(data: data, diameter: 68, lineWidth: 7)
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

struct WidgetHeader: View {
    let date: Date
    let theme: ThemeColor

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("Today")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
            Spacer(minLength: 2)
            Text(date, format: .dateTime.weekday(.abbreviated).day())
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.lightColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

struct ProgressRing: View {
    let data: TallyWidgetData
    let diameter: CGFloat
    let lineWidth: CGFloat

    private var countText: String {
        "\(data.completedHabits)/\(data.totalHabits)"
    }

    private var countFontSize: CGFloat {
        switch countText.count {
        case ...4: return diameter * 0.34
        case 5: return diameter * 0.28
        default: return diameter * 0.23
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(data.theme.mediumColor.opacity(0.9), lineWidth: lineWidth)

            ForEach(Array(data.habits.enumerated()), id: \.element.id) { index, habit in
                let segment = 1.0 / Double(max(data.habits.count, 1))
                let gap = data.habits.count > 1 ? min(0.028, segment * 0.16) : 0
                let start = Double(index) * segment + gap / 2
                let end = Double(index + 1) * segment - gap / 2
                let color = Color(hex: habit.colorHex) ?? .green

                Circle()
                    .trim(from: start, to: end)
                    .stroke(color.opacity(0.24), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))

                if habit.dailyProgress > 0 {
                    Circle()
                        .trim(from: start, to: start + (end - start) * habit.dailyProgress)
                        .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }

            VStack(spacing: -2) {
                Text(countText)
                    .font(.system(size: countFontSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("done")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(data.theme.lightColor)
            }
            .padding(.horizontal, lineWidth + 2)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Today's progress")
        .accessibilityValue("\(data.completedHabits) of \(data.totalHabits) habits complete")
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

    private var visibleHabits: [TallyWidgetHabitData] {
        Array(data.habits.prefix(data.habits.count > 4 ? 3 : 4))
    }

    private var hiddenCount: Int {
        max(data.habits.count - visibleHabits.count, 0)
    }

    var body: some View {
        VStack(spacing: 2) {
            ForEach(visibleHabits) { habit in
                HabitRowView(habit: habit, theme: data.theme)
            }
            if hiddenCount > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 11, weight: .semibold))
                    Text("+\(hiddenCount) more habit\(hiddenCount == 1 ? "" : "s")")
                        .font(.system(size: 11, weight: .medium))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(data.theme.lightColor)
                .frame(height: 18)
                .padding(.leading, 2)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(hiddenCount) more habits. Open Tally to see all.")
            }
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }
}

struct HabitRowView: View {
    let habit: TallyWidgetHabitData
    let theme: ThemeColor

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

        HStack(spacing: 8) {
            Image(systemName: habit.icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 26, height: 26)
                .background(color.opacity(0.20), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                Text(habit.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(habit.detailText)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(habit.isGoalMet ? Color.green : theme.lightColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(habit.name), \(habit.detailText)")
            .accessibilityValue(habit.isCompletedToday ? "Done today" : "Not done today")

            Spacer(minLength: 2)

            Button(intent: TallyWidgetToggleIntent(habitID: habit.id)) {
                ZStack {
                    Circle()
                        .fill(habit.isCompletedToday ? color : Color.clear)
                    Circle()
                        .strokeBorder(color.opacity(habit.isCompletedToday ? 0 : 0.65), lineWidth: 1.5)
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .opacity(habit.isCompletedToday ? 1 : 0)
                }
                .frame(width: 22, height: 22)
                .frame(width: 32, height: 29)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(toggleAccessibilityLabel)
            .accessibilityValue(habit.detailText)
        }
        .frame(height: 29)
    }
}

struct SmallCompleteButton: View {
    let habit: TallyWidgetHabitData
    let height: CGFloat

    private var color: Color {
        Color(hex: habit.colorHex) ?? .green
    }

    private var title: String {
        if habit.frequency == .daily && habit.dailyTarget > 1 {
            return "\(habit.name) \(min(habit.todayCount, habit.dailyTarget))/\(habit.dailyTarget)"
        }
        return "Complete \(habit.name)"
    }

    private var accessibilityTitle: String {
        if habit.frequency == .daily && habit.dailyTarget > 1 {
            return "Add one completion for \(habit.name) today"
        }
        return "Complete \(habit.name) today"
    }

    var body: some View {
        Button(intent: TallyWidgetToggleIntent(habitID: habit.id)) {
            HStack(spacing: 3) {
                Image(systemName: habit.icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(color.opacity(0.26), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(color.opacity(0.55), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityTitle)
    }
}

struct SmallAllDonePill: View {
    let height: CGFloat

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 11, weight: .semibold))
            Text("All done today")
                .font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(Color.green)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("All habits complete today")
    }
}

struct SmallEmptyWidgetView: View {
    let data: TallyWidgetData

    var body: some View {
        VStack(spacing: 0) {
            WidgetHeader(date: data.date, theme: data.theme)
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
            WidgetHeader(date: data.date, theme: data.theme)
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

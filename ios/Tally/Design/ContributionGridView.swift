//
//  ContributionGridView.swift
//  Tally
//

import SwiftUI

struct ContributionGridView: View {
    let habit: Habit
    let onDateTap: (Date) -> Void
    @AppStorage("daySwitchHour") private var daySwitchHour: Int = 0
    
    private let calendar = Calendar.current
    private let cellSize: CGFloat = 14
    private let spacing: CGFloat = 3
    
    init(habit: Habit, onDateTap: @escaping (Date) -> Void = { _ in }) {
        self.habit = habit
        self.onDateTap = onDateTap
    }
    
    private func weeksToShow(for width: CGFloat) -> Int {
        let availableWidth = width
        let cellWithSpacing = cellSize + spacing
        let weeks = Int(availableWidth / cellWithSpacing)
        return max(4, weeks)
    }
    
    private func dates(weeks: Int) -> [[Date]] {
        let _ = daySwitchHour
        let today = DateService.shared.startOfEffectiveDay(for: DateService.now())
        let startOfThisWeek = startOfWeek(for: today)
        
        guard let startDate = calendar.date(byAdding: .day, value: -(weeks - 1) * 7, to: startOfThisWeek) else {
            return []
        }
        
        var weekColumns: [[Date]] = []
        var currentDate = startDate
        
        for _ in 0..<weeks {
            var week: [Date] = []
            for _ in 0..<7 {
                week.append(currentDate)
                currentDate = calendar.date(byAdding: .day, value: 1, to: currentDate)!
            }
            weekColumns.append(week)
        }
        
        return weekColumns
    }

    private func isWeeklyGoalMet(for week: [Date], dayIndex: HabitDayIndex) -> Bool {
        guard habit.frequency == .weekly, habit.targetPerWeek > 0 else {
            return false
        }
        let completionsInWeek = week.reduce(0) { $0 + habit.completionCount(on: $1, using: dayIndex) }
        return completionsInWeek >= habit.targetPerWeek
    }
    
    private func startOfWeek(for date: Date) -> Date {
        let weekday = calendar.component(.weekday, from: date)
        let shift = (weekday - calendar.firstWeekday + 7) % 7
        return calendar.date(byAdding: .day, value: -shift, to: date)!
    }
    
    var body: some View {
        GeometryReader { geometry in
            let weeks = weeksToShow(for: geometry.size.width)
            let dateGrid = dates(weeks: weeks)
            let dayIndex = habit.makeDayIndex()
            let today = DateService.shared.startOfEffectiveDay(for: DateService.now())
            let habitColor = habit.color
            
            HStack(spacing: spacing) {
                ForEach(Array(dateGrid.enumerated()), id: \.offset) { _, week in
                    let weekGoalMet = isWeeklyGoalMet(for: week, dayIndex: dayIndex)
                    VStack(spacing: spacing) {
                        ForEach(week, id: \.self) { date in
                            ContributionCell(
                                date: date,
                                progress: habit.completionProgress(on: date, using: dayIndex),
                                isCompleted: habit.isCompletedOn(date: date, using: dayIndex),
                                isToday: date == today,
                                isFuture: date > today,
                                color: habitColor,
                                size: cellSize,
                                highlightWeek: weekGoalMet
                            )
                            .onTapGesture {
                                onDateTap(date)
                            }
                        }
                    }
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(weekGoalMet ? habitColor.opacity(0.18) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(weekGoalMet ? habitColor : Color.clear, lineWidth: 2)
                    )
                }
            }
        }
        .frame(height: 7 * cellSize + 6 * spacing)
    }
}

struct ContributionCell: View {
    let date: Date
    let progress: Double
    let isCompleted: Bool
    let isToday: Bool
    let isFuture: Bool
    let color: Color
    let size: CGFloat
    let highlightWeek: Bool
    
    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(cellColor)
            .frame(width: size, height: size)
            .overlay(
                RoundedRectangle(cornerRadius: 2)
                    .stroke(borderColor, lineWidth: borderWidth)
            )
    }

    private var borderColor: Color {
        if isToday {
            return color
        }
        if highlightWeek && !isCompleted && !isFuture {
            return color.opacity(0.85)
        }
        return Color.clear
    }

    private var borderWidth: CGFloat {
        if isToday {
            return 2
        }
        if highlightWeek && !isCompleted && !isFuture {
            return 1
        }
        return 0
    }
    
    private var cellColor: Color {
        if isFuture {
            return AppTheme.surfaceBackground
        } else if isCompleted {
            return color
        } else if progress > 0 {
            let opacity = 0.2 + (0.6 * min(progress, 1.0))
            return color.opacity(opacity)
        } else {
            return AppTheme.darkPurple
        }
    }
}

#Preview {
    ContributionGridView(habit: Habit(name: "Exercise"))
        .padding()
}

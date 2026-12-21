//
//  ExportService.swift
//  Tally
//

import Foundation
import SwiftData

struct ExportValidationError: LocalizedError {
    let message: String

    var errorDescription: String? { message }
}

struct ExportableHabitEntry: Codable, Equatable {
    let id: String
    let date: Date
    let completed: Bool
    let count: Int

    enum CodingKeys: String, CodingKey {
        case id
        case date
        case completed
        case count
    }

    init(id: String, date: Date, completed: Bool, count: Int) {
        self.id = id
        self.date = date
        self.completed = completed
        self.count = count
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        date = try container.decode(Date.self, forKey: .date)
        completed = try container.decode(Bool.self, forKey: .completed)
        count = try container.decodeIfPresent(Int.self, forKey: .count) ?? (completed ? 1 : 0)
    }
}

struct ExportableHabit: Codable, Equatable {
    let id: String
    let name: String
    let icon: String
    let colorHex: String
    let createdAt: Date
    let frequency: String
    let targetPerWeek: Int
    let dailyTarget: Int
    let sortOrder: Int
    let reminderEnabled: Bool
    let reminderType: String
    let reminderTime: Date?
    let reminderTimes: [Date]
    let periodicStartTime: Date?
    let periodicEndTime: Date?
    let periodicIntervalHours: Int
    let entries: [ExportableHabitEntry]
    let hasExplicitSortOrder: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case icon
        case colorHex
        case createdAt
        case frequency
        case targetPerWeek
        case dailyTarget
        case sortOrder
        case reminderEnabled
        case reminderType
        case reminderTime
        case reminderTimes
        case periodicStartTime
        case periodicEndTime
        case periodicIntervalHours
        case entries
    }
    
    init(
        id: String,
        name: String,
        icon: String,
        colorHex: String,
        createdAt: Date,
        frequency: String,
        targetPerWeek: Int,
        dailyTarget: Int,
        sortOrder: Int,
        reminderEnabled: Bool,
        reminderType: String,
        reminderTime: Date?,
        reminderTimes: [Date],
        periodicStartTime: Date?,
        periodicEndTime: Date?,
        periodicIntervalHours: Int,
        entries: [ExportableHabitEntry],
        hasExplicitSortOrder: Bool = true
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.colorHex = colorHex
        self.createdAt = createdAt
        self.frequency = frequency
        self.targetPerWeek = targetPerWeek
        self.dailyTarget = dailyTarget
        self.sortOrder = sortOrder
        self.reminderEnabled = reminderEnabled
        self.reminderType = reminderType
        self.reminderTime = reminderTime
        self.reminderTimes = reminderTimes
        self.periodicStartTime = periodicStartTime
        self.periodicEndTime = periodicEndTime
        self.periodicIntervalHours = periodicIntervalHours
        self.entries = entries
        self.hasExplicitSortOrder = hasExplicitSortOrder
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        icon = try container.decode(String.self, forKey: .icon)
        colorHex = try container.decode(String.self, forKey: .colorHex)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        frequency = try container.decode(String.self, forKey: .frequency)
        targetPerWeek = try container.decode(Int.self, forKey: .targetPerWeek)
        dailyTarget = try container.decodeIfPresent(Int.self, forKey: .dailyTarget) ?? 1
        sortOrder = try container.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
        reminderEnabled = try container.decode(Bool.self, forKey: .reminderEnabled)
        reminderType = try container.decode(String.self, forKey: .reminderType)
        reminderTime = try container.decodeIfPresent(Date.self, forKey: .reminderTime)
        reminderTimes = try container.decodeIfPresent([Date].self, forKey: .reminderTimes) ?? []
        periodicStartTime = try container.decodeIfPresent(Date.self, forKey: .periodicStartTime)
        periodicEndTime = try container.decodeIfPresent(Date.self, forKey: .periodicEndTime)
        periodicIntervalHours = try container.decode(Int.self, forKey: .periodicIntervalHours)
        entries = try container.decode([ExportableHabitEntry].self, forKey: .entries)
        hasExplicitSortOrder = container.contains(.sortOrder)
    }
}

struct ExportData: Codable, Equatable {
    let exportedAt: Date
    let appVersion: String
    let habits: [ExportableHabit]
}

class ExportService {
    static let shared = ExportService()

    private static let exportFilePrefix = "tally-export-"
    
    private init() {}
    
    func convertToExportable(habit: Habit) -> ExportableHabit {
        ExportableHabit(
            id: habit.id.uuidString,
            name: habit.name,
            icon: habit.icon,
            colorHex: habit.colorHex,
            createdAt: habit.createdAt,
            frequency: habit.frequencyRaw,
            targetPerWeek: habit.targetPerWeek,
            dailyTarget: habit.dailyTarget,
            sortOrder: habit.sortOrder,
            reminderEnabled: habit.reminderEnabled,
            reminderType: habit.reminderTypeRaw,
            reminderTime: habit.reminderTime,
            reminderTimes: habit.reminderTimes,
            periodicStartTime: habit.periodicStartTime,
            periodicEndTime: habit.periodicEndTime,
            periodicIntervalHours: habit.periodicIntervalHours,
            entries: habit.entries.map { entry in
                ExportableHabitEntry(
                    id: entry.id.uuidString,
                    date: entry.date,
                    completed: entry.completed,
                    count: entry.count
                )
            }
        )
    }
    
    func encodeToJSON(exportData: ExportData) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(exportData)
    }
    
    func decodeFromJSON(data: Data) throws -> ExportData {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: value) {
                return date
            }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: value) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO-8601 date: \(value)"
            )
        }
        let decoded = try decoder.decode(ExportData.self, from: data)
        try validate(decoded)
        return decoded
    }

    private func validate(_ exportData: ExportData) throws {
        guard validDate(exportData.exportedAt) else {
            throw ExportValidationError(message: "The export date is invalid.")
        }
        guard exportData.habits.count <= 1000 else {
            throw ExportValidationError(message: "The export contains too many habits.")
        }

        var habitIds = Set<UUID>()
        for (index, habit) in exportData.habits.enumerated() {
            let label = "Habit \(index + 1)"
            guard let habitId = UUID(uuidString: habit.id), habitIds.insert(habitId).inserted else {
                throw ExportValidationError(message: "\(label) has an invalid or duplicate identifier.")
            }
            let name = habit.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= 200 else {
                throw ExportValidationError(message: "\(label) has an invalid name.")
            }
            guard !habit.icon.isEmpty, habit.icon.count <= 100 else {
                throw ExportValidationError(message: "\(label) has an invalid icon.")
            }
            guard habit.colorHex.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil else {
                throw ExportValidationError(message: "\(label) has an invalid color.")
            }
            guard validDate(habit.createdAt) else {
                throw ExportValidationError(message: "\(label) has an invalid creation date.")
            }
            guard HabitFrequency(rawValue: habit.frequency) != nil else {
                throw ExportValidationError(message: "\(label) has an invalid frequency.")
            }
            guard ReminderType(rawValue: habit.reminderType) != nil else {
                throw ExportValidationError(message: "\(label) has an invalid reminder type.")
            }
            guard (1...7).contains(habit.targetPerWeek) else {
                throw ExportValidationError(message: "\(label) has an invalid weekly target.")
            }
            guard (1...24).contains(habit.dailyTarget) else {
                throw ExportValidationError(message: "\(label) has an invalid daily target.")
            }
            guard (0...1_000_000).contains(habit.sortOrder) else {
                throw ExportValidationError(message: "\(label) has an invalid sort order.")
            }
            guard (1...24).contains(habit.periodicIntervalHours) else {
                throw ExportValidationError(message: "\(label) has an invalid reminder interval.")
            }
            guard habit.reminderTimes.count <= 64 else {
                throw ExportValidationError(message: "\(label) has too many reminder times.")
            }
            if let reminderTime = habit.reminderTime, !validDate(reminderTime) {
                throw ExportValidationError(message: "\(label) has an invalid reminder time.")
            }
            guard habit.reminderTimes.allSatisfy(validDate) else {
                throw ExportValidationError(message: "\(label) has an invalid reminder time.")
            }
            if habit.reminderEnabled, ReminderType(rawValue: habit.reminderType) == .periodic {
                guard let start = habit.periodicStartTime, let end = habit.periodicEndTime, validDate(start), validDate(end) else {
                    throw ExportValidationError(message: "\(label) is missing valid periodic reminder times.")
                }
            } else {
                if let start = habit.periodicStartTime, !validDate(start) {
                    throw ExportValidationError(message: "\(label) has an invalid periodic start time.")
                }
                if let end = habit.periodicEndTime, !validDate(end) {
                    throw ExportValidationError(message: "\(label) has an invalid periodic end time.")
                }
            }
            guard habit.entries.count <= 50_000 else {
                throw ExportValidationError(message: "\(label) has too many entries.")
            }

            var entryIds = Set<UUID>()
            for entry in habit.entries {
                guard let entryId = UUID(uuidString: entry.id), entryIds.insert(entryId).inserted else {
                    throw ExportValidationError(message: "\(label) has an entry with an invalid or duplicate identifier.")
                }
                guard validDate(entry.date) else {
                    throw ExportValidationError(message: "\(label) has an entry with an invalid date.")
                }
                guard (0...1000).contains(entry.count) else {
                    throw ExportValidationError(message: "\(label) has an entry with an invalid count.")
                }
            }
        }
    }

    private func validDate(_ date: Date) -> Bool {
        let timestamp = date.timeIntervalSince1970
        return timestamp.isFinite && abs(timestamp) <= 253_402_300_800
    }

    @MainActor
    @discardableResult
    func applyImport(_ exportData: ExportData, to existingHabits: [Habit], context: ModelContext) -> [Habit] {
        var habitsById: [UUID: Habit] = [:]
        existingHabits.forEach { habit in
            habitsById[habit.id] = habit
        }

        let currentMaxSortOrder = existingHabits.map(\.sortOrder).max() ?? -1
        var nextSortOrder = currentMaxSortOrder + 1

        for exportHabit in exportData.habits {
            let habitId = UUID(uuidString: exportHabit.id)
            let frequency = HabitFrequency(rawValue: exportHabit.frequency) ?? .daily
            let reminderType = ReminderType(rawValue: exportHabit.reminderType) ?? .single
            let importedSortOrder = exportHabit.hasExplicitSortOrder ? exportHabit.sortOrder : nextSortOrder

            let habit: Habit
            if let habitId, let existing = habitsById[habitId] {
                habit = existing
            } else {
                habit = Habit(
                    name: exportHabit.name,
                    icon: exportHabit.icon,
                    colorHex: exportHabit.colorHex,
                    reminderTime: exportHabit.reminderTime,
                    reminderTimes: exportHabit.reminderTimes,
                    reminderEnabled: exportHabit.reminderEnabled,
                    frequency: frequency,
                    targetPerWeek: exportHabit.targetPerWeek,
                    dailyTarget: exportHabit.dailyTarget,
                    sortOrder: importedSortOrder,
                    reminderType: reminderType,
                    periodicStartTime: exportHabit.periodicStartTime,
                    periodicEndTime: exportHabit.periodicEndTime,
                    periodicIntervalHours: exportHabit.periodicIntervalHours
                )

                habit.id = habitId ?? UUID()
                habit.createdAt = exportHabit.createdAt
                context.insert(habit)
                habitsById[habit.id] = habit
                nextSortOrder += 1
            }

            habit.name = exportHabit.name
            habit.icon = exportHabit.icon
            habit.colorHex = exportHabit.colorHex
            habit.reminderTime = exportHabit.reminderTime
            habit.reminderTimes = exportHabit.reminderTimes
            habit.reminderEnabled = exportHabit.reminderEnabled
            habit.frequency = frequency
            habit.targetPerWeek = exportHabit.targetPerWeek
            habit.dailyTarget = exportHabit.dailyTarget
            habit.reminderType = reminderType
            habit.periodicStartTime = exportHabit.periodicStartTime
            habit.periodicEndTime = exportHabit.periodicEndTime
            habit.periodicIntervalHours = exportHabit.periodicIntervalHours
            habit.createdAt = exportHabit.createdAt
            if exportHabit.hasExplicitSortOrder {
                habit.sortOrder = exportHabit.sortOrder
            }

            var entriesById: [UUID: HabitEntry] = [:]
            habit.entries.forEach { entry in
                entriesById[entry.id] = entry
            }

            for entry in exportHabit.entries {
                let entryId = UUID(uuidString: entry.id)
                if let entryId, let existingEntry = entriesById[entryId] {
                    existingEntry.date = entry.date
                    existingEntry.completed = entry.completed
                    existingEntry.count = entry.count
                } else {
                    let habitEntry = HabitEntry(
                        date: entry.date,
                        completed: entry.completed,
                        count: entry.count
                    )
                    habitEntry.id = entryId ?? UUID()
                    habitEntry.habit = habit
                    habit.entries.append(habitEntry)
                    context.insert(habitEntry)
                }
            }
        }

        try? context.save()
        return Array(habitsById.values)
    }
    
    func exportToJSON(habits: [Habit]) throws -> Data {
        let exportableHabits = habits.map { convertToExportable(habit: $0) }
        
        let exportData = ExportData(
            exportedAt: Date(),
            appVersion: AppVersion.version,
            habits: exportableHabits
        )
        
        return try encodeToJSON(exportData: exportData)
    }
    
    func generateExportURL(habits: [Habit]) throws -> URL {
        let data = try exportToJSON(habits: habits)
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let dateString = dateFormatter.string(from: Date())
        
        let fileName = "\(Self.exportFilePrefix)\(dateString).json"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        
        try data.write(to: tempURL)
        
        return tempURL
    }

    func removeExportFile(at url: URL) {
        let fileManager = FileManager.default
        let tempDirectory = fileManager.temporaryDirectory.standardizedFileURL
        let target = url.standardizedFileURL
        guard target.deletingLastPathComponent() == tempDirectory,
              target.lastPathComponent.hasPrefix(Self.exportFilePrefix),
              target.pathExtension == "json" else { return }
        try? fileManager.removeItem(at: target)
    }

    func removeAllExportFiles() {
        let fileManager = FileManager.default
        guard let urls = try? fileManager.contentsOfDirectory(
            at: fileManager.temporaryDirectory,
            includingPropertiesForKeys: nil
        ) else { return }
        for url in urls where url.lastPathComponent.hasPrefix(Self.exportFilePrefix) && url.pathExtension == "json" {
            try? fileManager.removeItem(at: url)
        }
    }
}

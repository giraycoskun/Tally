//
//  ExportServiceTests.swift
//  TallyTests
//

import Testing
import Foundation
import SwiftData
@testable import Tally

@Suite
struct ExportServiceTests {
    
    let exportService = ExportService.shared
    
    // MARK: - Helper Methods
    
    private func createSampleExportableHabit(
        id: String = UUID().uuidString,
        name: String = "Test Habit",
        createdAt: Date = Date(),
        sortOrder: Int = 0,
        entries: [ExportableHabitEntry] = []
    ) -> ExportableHabit {
        ExportableHabit(
            id: id,
            name: name,
            icon: "checkmark.circle",
            colorHex: "#4CAF50",
            createdAt: createdAt,
            frequency: "Daily",
            targetPerWeek: 7,
            dailyTarget: 1,
            sortOrder: sortOrder,
            reminderEnabled: false,
            reminderType: "Single",
            reminderTime: nil,
            reminderTimes: [],
            periodicStartTime: nil,
            periodicEndTime: nil,
            periodicIntervalHours: 2,
            entries: entries
        )
    }
    
    private func createSampleEntry(completed: Bool = true) -> ExportableHabitEntry {
        ExportableHabitEntry(id: UUID().uuidString, date: Date(), completed: completed, count: completed ? 1 : 0)
    }
    
    // MARK: - JSON Encoding/Decoding Tests
    
    @Test func exportToJSONUsesAppVersion() throws {
        let data = try exportService.exportToJSON(habits: [])
        let decoded = try exportService.decodeFromJSON(data: data)
        #expect(decoded.appVersion == AppVersion.version)
    }

    @Test func encodeAndDecodeEmptyHabits() throws {
        let exportData = ExportData(
            exportedAt: Date(),
            appVersion: "1.0.0",
            habits: []
        )
        
        let data = try exportService.encodeToJSON(exportData: exportData)
        let decoded = try exportService.decodeFromJSON(data: data)
        
        #expect(decoded.habits.isEmpty)
        #expect(decoded.appVersion == "1.0.0")
    }
    
    @Test func encodeAndDecodeHabitWithEntries() throws {
        let entry = createSampleEntry(completed: true)
        let habit = createSampleExportableHabit(name: "Exercise", entries: [entry])
        
        let exportData = ExportData(
            exportedAt: Date(),
            appVersion: "1.0.0",
            habits: [habit]
        )
        
        let encoded = try exportService.encodeToJSON(exportData: exportData)
        let decoded = try exportService.decodeFromJSON(data: encoded)
        
        #expect(decoded.habits.count == 1)
        #expect(decoded.habits[0].name == "Exercise")
        #expect(decoded.habits[0].entries.count == 1)
        #expect(decoded.habits[0].entries[0].completed == true)
    }
    
    @Test func encodeDatesInISO8601Format() throws {
        let fixedDate = ISO8601DateFormatter().date(from: "2026-02-07T12:00:00Z")!
        let habit = createSampleExportableHabit(createdAt: fixedDate)
        
        let exportData = ExportData(
            exportedAt: fixedDate,
            appVersion: "1.0.0",
            habits: [habit]
        )
        
        let data = try exportService.encodeToJSON(exportData: exportData)
        let jsonString = String(data: data, encoding: .utf8)!
        
        #expect(jsonString.contains("2026-02-07T12:00:00Z"))
    }
    
    @Test func encodeMultipleHabits() throws {
        let habits = [
            createSampleExportableHabit(name: "Habit 1"),
            createSampleExportableHabit(name: "Habit 2"),
            createSampleExportableHabit(name: "Habit 3")
        ]
        
        let exportData = ExportData(
            exportedAt: Date(),
            appVersion: "1.0.0",
            habits: habits
        )
        
        let encoded = try exportService.encodeToJSON(exportData: exportData)
        let decoded = try exportService.decodeFromJSON(data: encoded)
        
        #expect(decoded.habits.count == 3)
    }
    
    @Test func handleSpecialCharactersInName() throws {
        let habit = createSampleExportableHabit(name: "Exercise & Yoga \"Daily\" <routine>")
        
        let exportData = ExportData(
            exportedAt: Date(),
            appVersion: "1.0.0",
            habits: [habit]
        )
        
        let encoded = try exportService.encodeToJSON(exportData: exportData)
        let decoded = try exportService.decodeFromJSON(data: encoded)
        
        #expect(decoded.habits[0].name == "Exercise & Yoga \"Daily\" <routine>")
    }
    
    @Test func handleUnicodeCharacters() throws {
        let habit = createSampleExportableHabit(name: "运动 🏃‍♂️ Übung")
        
        let exportData = ExportData(
            exportedAt: Date(),
            appVersion: "1.0.0",
            habits: [habit]
        )
        
        let encoded = try exportService.encodeToJSON(exportData: exportData)
        let decoded = try exportService.decodeFromJSON(data: encoded)
        
        #expect(decoded.habits[0].name == "运动 🏃‍♂️ Übung")
    }
    
    // MARK: - Error Handling Tests
    
    @Test func decodeInvalidJSONThrows() {
        let invalidJSON = Data("not valid json".utf8)
        #expect(throws: Error.self) {
            try exportService.decodeFromJSON(data: invalidJSON)
        }
    }
    
    @Test func decodeEmptyDataThrows() {
        #expect(throws: Error.self) {
            try exportService.decodeFromJSON(data: Data())
        }
    }
    
    @Test func decodesWebExportsWithFractionalSeconds() throws {
        let decoded = try exportService.decodeFromJSON(data: makeWebExportJSON(frequency: "Daily", targetPerWeek: 7))
        let expectedEntryDate = ISO8601DateFormatter().date(from: "2026-02-01T00:00:00Z")
        #expect(decoded.appVersion == "1.0.0-web")
        #expect(decoded.habits.count == 1)
        #expect(decoded.habits[0].entries.first?.date == expectedEntryDate)
    }

    @Test func rejectsNonPositiveWeeklyTarget() {
        #expect(throws: ExportValidationError.self) {
            try exportService.decodeFromJSON(data: makeWebExportJSON(targetPerWeek: 0))
        }
    }

    @Test func rejectsNonPositivePeriodicInterval() {
        let data = makeWebExportJSON(periodicIntervalHours: 0, reminderEnabled: true, reminderType: "Periodic")
        #expect(throws: ExportValidationError.self) {
            try exportService.decodeFromJSON(data: data)
        }
    }

    @Test func rejectsInvalidIdentifiersBoundsAndEnums() {
        #expect(throws: ExportValidationError.self) {
            try exportService.decodeFromJSON(data: makeWebExportJSON(id: "not-a-uuid"))
        }
        #expect(throws: ExportValidationError.self) {
            try exportService.decodeFromJSON(data: makeWebExportJSON(entryCount: 1001))
        }
        #expect(throws: ExportValidationError.self) {
            try exportService.decodeFromJSON(data: makeWebExportJSON(frequency: "Monthly"))
        }
    }

    @Test func distinguishesExplicitZeroSortOrderFromMissingField() throws {
        let explicit = try exportService.decodeFromJSON(data: makeWebExportJSON())
        #expect(explicit.habits[0].hasExplicitSortOrder)
        #expect(explicit.habits[0].sortOrder == 0)

        let json = String(data: makeWebExportJSON(), encoding: .utf8)!.replacingOccurrences(of: "\"sortOrder\": 0,", with: "")
        let legacy = try exportService.decodeFromJSON(data: Data(json.utf8))
        #expect(!legacy.habits[0].hasExplicitSortOrder)
    }

    @Test func removesOnlyTallyExportFiles() throws {
        let fileManager = FileManager.default
        let tempDirectory = fileManager.temporaryDirectory
        let exportURL = try exportService.generateExportURL(habits: [])
        let fakeExportURL = tempDirectory.appendingPathComponent("tally-export-1900-01-01.json")
        let otherURL = tempDirectory.appendingPathComponent("not-a-tally-export.json")
        try Data("{}".utf8).write(to: fakeExportURL)
        try Data("{}".utf8).write(to: otherURL)
        defer {
            try? fileManager.removeItem(at: exportURL)
            try? fileManager.removeItem(at: fakeExportURL)
            try? fileManager.removeItem(at: otherURL)
        }

        #expect(fileManager.fileExists(atPath: exportURL.path))
        exportService.removeExportFile(at: exportURL)
        #expect(!fileManager.fileExists(atPath: exportURL.path))

        try Data("{}".utf8).write(to: exportURL)
        exportService.removeAllExportFiles()
        #expect(!fileManager.fileExists(atPath: exportURL.path))
        #expect(!fileManager.fileExists(atPath: fakeExportURL.path))
        #expect(fileManager.fileExists(atPath: otherURL.path))

        exportService.removeExportFile(at: otherURL)
        #expect(fileManager.fileExists(atPath: otherURL.path))
    }

    @Test @MainActor func importAppliesZeroSortOrderToExistingHabits() throws {
        let container = try ModelContainer(
            for: Habit.self,
            HabitEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let habitA = Habit(name: "A", sortOrder: 0)
        let habitB = Habit(name: "B", sortOrder: 1)
        context.insert(habitA)
        context.insert(habitB)
        try context.save()

        let exportData = ExportData(
            exportedAt: Date(),
            appVersion: "1.0.0",
            habits: [
                createSampleExportableHabit(id: habitB.id.uuidString, name: "B", sortOrder: 0),
                createSampleExportableHabit(id: habitA.id.uuidString, name: "A", sortOrder: 1)
            ]
        )
        let imported = ExportService.shared.applyImport(exportData, to: [habitA, habitB], context: context)

        #expect(imported.count == 2)
        #expect(habitB.sortOrder == 0)
        #expect(habitA.sortOrder == 1)
    }

    @Test @MainActor func applyImportReturnsNewAndExistingHabits() throws {
        let container = try ModelContainer(
            for: Habit.self,
            HabitEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let existing = Habit(name: "Existing", sortOrder: 0)
        context.insert(existing)
        try context.save()
        let newId = UUID()

        let exportData = ExportData(
            exportedAt: Date(),
            appVersion: "1.0.0",
            habits: [
                createSampleExportableHabit(id: existing.id.uuidString, name: "Existing Updated", sortOrder: 0),
                createSampleExportableHabit(id: newId.uuidString, name: "New", sortOrder: 1)
            ]
        )
        let imported = ExportService.shared.applyImport(exportData, to: [existing], context: context)

        #expect(imported.count == 2)
        #expect(Set(imported.map(\.id)) == Set([existing.id, newId]))
        #expect(imported.first(where: { $0.id == existing.id })?.name == "Existing Updated")
    }

    private func makeWebExportJSON(
        id: String = "11111111-1111-4111-8111-111111111111",
        entryId: String = "22222222-2222-4222-8222-222222222222",
        frequency: String = "Weekly",
        targetPerWeek: Int = 2,
        dailyTarget: Int = 1,
        periodicIntervalHours: Int = 2,
        reminderEnabled: Bool = false,
        reminderType: String = "Single",
        entryCount: Int = 1
    ) -> Data {
        let json = """
        {
          "exportedAt": "2026-02-07T12:00:00.000Z",
          "appVersion": "1.0.0-web",
          "habits": [
            {
              "id": "\(id)",
              "name": "Read",
              "icon": "book.fill",
              "colorHex": "#4CAF50",
              "createdAt": "2026-02-01T09:30:00.000Z",
              "frequency": "\(frequency)",
              "targetPerWeek": \(targetPerWeek),
              "dailyTarget": \(dailyTarget),
              "sortOrder": 0,
              "reminderEnabled": \(reminderEnabled),
              "reminderType": "\(reminderType)",
              "reminderTime": null,
              "reminderTimes": [],
              "periodicStartTime": "2026-01-01T08:00:00.000Z",
              "periodicEndTime": "2026-01-01T22:00:00.000Z",
              "periodicIntervalHours": \(periodicIntervalHours),
              "entries": [
                {
                  "id": "\(entryId)",
                  "date": "2026-02-01T00:00:00.000Z",
                  "completed": true,
                  "count": \(entryCount)
                }
              ]
            }
          ]
        }
        """
        return Data(json.utf8)
    }
    
    // MARK: - Equatable Tests
    
    @Test func exportDataEquatable() {
        let date = Date(timeIntervalSince1970: 1000)
        let data1 = ExportData(exportedAt: date, appVersion: "1.0", habits: [])
        let data2 = ExportData(exportedAt: date, appVersion: "1.0", habits: [])
        let data3 = ExportData(exportedAt: date, appVersion: "2.0", habits: [])
        
        #expect(data1 == data2)
        #expect(data1 != data3)
    }
}

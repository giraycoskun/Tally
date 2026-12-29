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

    private func makeInMemoryContainer() throws -> ModelContainer {
        try ModelContainer(
            for: Habit.self,
            HabitEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    private func fixedDate(_ string: String) -> Date {
        ISO8601DateFormatter().date(from: string)!
    }

    @Test @MainActor func roundTripRestoresHabitsOrderingHistorySettingsAndNotificationsIntoCleanInstall() throws {
        let sourceSuite = "ExportServiceTests-source-\(UUID().uuidString)"
        let destSuite = "ExportServiceTests-dest-\(UUID().uuidString)"
        let sourceDefaults = UserDefaults(suiteName: sourceSuite)!
        let destDefaults = UserDefaults(suiteName: destSuite)!
        defer {
            sourceDefaults.removePersistentDomain(forName: sourceSuite)
            destDefaults.removePersistentDomain(forName: destSuite)
        }

        let readId = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
        let workoutId = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!
        let readEntries = [
            (UUID(uuidString: "22222222-2222-4222-8222-222222222222")!, fixedDate("2026-02-01T00:00:00Z"), true, 2),
            (UUID(uuidString: "22222222-2222-4222-8222-222222222223")!, fixedDate("2026-02-02T00:00:00Z"), false, 1),
            (UUID(uuidString: "22222222-2222-4222-8222-222222222224")!, fixedDate("2026-02-03T00:00:00Z"), true, 2)
        ]
        let workoutEntryId = UUID(uuidString: "44444444-4444-4444-8444-444444444444")!

        let reminderTimes = [fixedDate("2026-02-01T09:30:00Z"), fixedDate("2026-02-01T21:00:00Z")]
        let periodicStart = fixedDate("2026-02-01T08:00:00Z")
        let periodicEnd = fixedDate("2026-02-01T20:00:00Z")
        let readCreatedAt = fixedDate("2026-02-01T09:30:00Z")
        let workoutCreatedAt = fixedDate("2026-01-15T07:00:00Z")

        sourceDefaults.set("Teal", forKey: "selectedTheme")
        sourceDefaults.set(3, forKey: "daySwitchHour")
        sourceDefaults.set(false, forKey: NotificationService.notificationsEnabledKey)

        let sourceContainer = try makeInMemoryContainer()
        let sourceContext = sourceContainer.mainContext
        let read = Habit(
            name: "Read",
            icon: "book.fill",
            colorHex: "#4CAF50",
            reminderEnabled: true,
            frequency: .daily,
            targetPerWeek: 7,
            dailyTarget: 2,
            sortOrder: 5,
            reminderType: .single
        )
        read.id = readId
        read.createdAt = readCreatedAt
        read.reminderTimes = reminderTimes
        sourceContext.insert(read)

        let workout = Habit(
            name: "Workout",
            icon: "figure.run",
            colorHex: "#FF7043",
            reminderEnabled: true,
            frequency: .weekly,
            targetPerWeek: 4,
            dailyTarget: 1,
            sortOrder: 1,
            reminderType: .periodic,
            periodicStartTime: periodicStart,
            periodicEndTime: periodicEnd,
            periodicIntervalHours: 3
        )
        workout.id = workoutId
        workout.createdAt = workoutCreatedAt
        sourceContext.insert(workout)

        for (id, date, completed, count) in readEntries {
            let entry = HabitEntry(date: date, completed: completed, count: count)
            entry.id = id
            entry.habit = read
            read.entries.append(entry)
            sourceContext.insert(entry)
        }
        let workoutEntry = HabitEntry(date: fixedDate("2026-02-04T00:00:00Z"), completed: true, count: 1)
        workoutEntry.id = workoutEntryId
        workoutEntry.habit = workout
        workout.entries.append(workoutEntry)
        sourceContext.insert(workoutEntry)
        try sourceContext.save()

        let sourceInbox = NotificationInbox(defaults: sourceDefaults)
        let deliveredRead = fixedDate("2026-02-05T09:30:00Z")
        let readNotification = sourceInbox.record(
            identifier: "\(readId.uuidString)-single-0",
            habitId: readId,
            title: "Time for Read",
            body: "Don't break the chain!",
            deliveredAt: deliveredRead
        )
        sourceInbox.markRead(id: readNotification.id, at: deliveredRead.addingTimeInterval(30))
        sourceInbox.record(
            identifier: "deleted-habit-single-0",
            habitId: nil,
            title: "Reminder",
            body: "Body",
            deliveredAt: fixedDate("2026-02-04T21:00:00Z")
        )

        let exportedData = try exportService.exportToJSON(habits: [workout, read], defaults: sourceDefaults, inbox: sourceInbox)
        let decoded = try exportService.decodeFromJSON(data: exportedData)
        #expect(decoded.settings == ExportSettings(selectedTheme: "Teal", daySwitchHour: 3, notificationsEnabled: false))
        #expect(decoded.notificationHistory.count == 2)
        #expect(decoded.habits.count == 2)

        #expect(destDefaults.string(forKey: "selectedTheme") == nil)
        let destContainer = try makeInMemoryContainer()
        let destContext = destContainer.mainContext
        let destInbox = NotificationInbox(defaults: destDefaults)
        let imported = exportService.applyImport(decoded, to: [], context: destContext, defaults: destDefaults, inbox: destInbox)
        #expect(imported.count == 2)

        let restored = try destContext.fetch(
            FetchDescriptor<Habit>(sortBy: [SortDescriptor(\Habit.sortOrder), SortDescriptor(\Habit.createdAt)])
        )
        #expect(restored.map(\.id) == [workoutId, readId])
        #expect(restored.map(\.sortOrder) == [1, 5])

        let restoredRead = try #require(restored.first { $0.id == readId })
        #expect(restoredRead.name == "Read")
        #expect(restoredRead.icon == "book.fill")
        #expect(restoredRead.colorHex == "#4CAF50")
        #expect(restoredRead.createdAt == readCreatedAt)
        #expect(restoredRead.frequency == .daily)
        #expect(restoredRead.targetPerWeek == 7)
        #expect(restoredRead.dailyTarget == 2)
        #expect(restoredRead.reminderEnabled)
        #expect(restoredRead.reminderType == .single)
        #expect(restoredRead.reminderTimes == reminderTimes)
        #expect(restoredRead.entries.count == 3)
        for (id, date, completed, count) in readEntries {
            let entry = try #require(restoredRead.entries.first { $0.id == id })
            #expect(entry.date == date)
            #expect(entry.completed == completed)
            #expect(entry.count == count)
        }

        let restoredWorkout = try #require(restored.first { $0.id == workoutId })
        #expect(restoredWorkout.name == "Workout")
        #expect(restoredWorkout.icon == "figure.run")
        #expect(restoredWorkout.colorHex == "#FF7043")
        #expect(restoredWorkout.createdAt == workoutCreatedAt)
        #expect(restoredWorkout.frequency == .weekly)
        #expect(restoredWorkout.targetPerWeek == 4)
        #expect(restoredWorkout.reminderEnabled)
        #expect(restoredWorkout.reminderType == .periodic)
        #expect(restoredWorkout.periodicStartTime == periodicStart)
        #expect(restoredWorkout.periodicEndTime == periodicEnd)
        #expect(restoredWorkout.periodicIntervalHours == 3)
        #expect(restoredWorkout.entries.count == 1)
        let restoredWorkoutEntry = try #require(restoredWorkout.entries.first)
        #expect(restoredWorkoutEntry.id == workoutEntryId)
        #expect(restoredWorkoutEntry.date == fixedDate("2026-02-04T00:00:00Z"))

        #expect(destDefaults.string(forKey: "selectedTheme") == "Teal")
        #expect(destDefaults.integer(forKey: "daySwitchHour") == 3)
        #expect(destDefaults.object(forKey: NotificationService.notificationsEnabledKey) as? Bool == false)
        #expect(destInbox.records == sourceInbox.records)
        #expect(NotificationInbox(defaults: destDefaults).records == sourceInbox.records)

        let reexported = try exportService.exportToJSON(habits: restored, defaults: destDefaults, inbox: destInbox)
        let redecoded = try exportService.decodeFromJSON(data: reexported)
        func normalized(_ habits: [ExportableHabit]) -> [ExportableHabit] {
            habits.map { habit in
                ExportableHabit(
                    id: habit.id,
                    name: habit.name,
                    icon: habit.icon,
                    colorHex: habit.colorHex,
                    createdAt: habit.createdAt,
                    frequency: habit.frequency,
                    targetPerWeek: habit.targetPerWeek,
                    dailyTarget: habit.dailyTarget,
                    sortOrder: habit.sortOrder,
                    reminderEnabled: habit.reminderEnabled,
                    reminderType: habit.reminderType,
                    reminderTime: habit.reminderTime,
                    reminderTimes: habit.reminderTimes,
                    periodicStartTime: habit.periodicStartTime,
                    periodicEndTime: habit.periodicEndTime,
                    periodicIntervalHours: habit.periodicIntervalHours,
                    entries: habit.entries.sorted { $0.id < $1.id },
                    hasExplicitSortOrder: habit.hasExplicitSortOrder
                )
            }
        }
        #expect(normalized(redecoded.habits) == normalized(decoded.habits))
        #expect(redecoded.settings == decoded.settings)
        #expect(redecoded.notificationHistory == decoded.notificationHistory)
    }

    @Test @MainActor func legacyExportWithoutSettingsPreservesPreferencesAndNotificationHistory() throws {
        let suiteName = "ExportServiceTests-legacy-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("Green", forKey: "selectedTheme")
        defaults.set(1, forKey: "daySwitchHour")
        defaults.set(false, forKey: NotificationService.notificationsEnabledKey)

        let inbox = NotificationInbox(defaults: defaults)
        inbox.record(
            identifier: "existing-event",
            habitId: nil,
            title: "Existing",
            body: "Body",
            deliveredAt: fixedDate("2026-02-01T00:00:00Z")
        )

        let decoded = try exportService.decodeFromJSON(data: makeWebExportJSON())
        #expect(decoded.settings == nil)
        #expect(decoded.notificationHistory.isEmpty)

        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let imported = exportService.applyImport(decoded, to: [], context: context, defaults: defaults, inbox: inbox)
        #expect(imported.count == 1)
        #expect(imported.first?.name == "Read")
        #expect(imported.first?.entries.count == 1)

        #expect(defaults.string(forKey: "selectedTheme") == "Green")
        #expect(defaults.integer(forKey: "daySwitchHour") == 1)
        #expect(defaults.object(forKey: NotificationService.notificationsEnabledKey) as? Bool == false)
        #expect(inbox.records.map(\.title) == ["Existing"])
    }

    @Test func rejectsInvalidSettingsAndNotificationHistory() throws {
        let base = String(data: makeWebExportJSON(), encoding: .utf8)!
        func withRootFields(_ fields: String) -> Data {
            Data(base.replacingOccurrences(of: "\"habits\"", with: "\(fields),\n  \"habits\"").utf8)
        }

        let invalidTheme = withRootFields("\"settings\": {\"selectedTheme\": \"Neon\", \"daySwitchHour\": 3, \"notificationsEnabled\": true}")
        #expect(throws: ExportValidationError.self) {
            try exportService.decodeFromJSON(data: invalidTheme)
        }
        let invalidHour = withRootFields("\"settings\": {\"selectedTheme\": \"Teal\", \"daySwitchHour\": 7, \"notificationsEnabled\": true}")
        #expect(throws: ExportValidationError.self) {
            try exportService.decodeFromJSON(data: invalidHour)
        }
        let invalidNotificationId = withRootFields("""
        "notificationHistory": [{"id": "not-a-uuid", "notificationIdentifier": "x", "habitId": null, "title": "T", "body": "B", "deliveredAt": "2026-02-01T00:00:00Z", "readAt": null}]
        """)
        #expect(throws: ExportValidationError.self) {
            try exportService.decodeFromJSON(data: invalidNotificationId)
        }
        let valid = withRootFields("""
        "settings": {"selectedTheme": "Teal", "daySwitchHour": 3, "notificationsEnabled": false},
          "notificationHistory": [{"id": "55555555-5555-4555-8555-555555555555", "notificationIdentifier": "11111111-1111-4111-8111-111111111111-single-0", "habitId": "11111111-1111-4111-8111-111111111111", "title": "Time for Read", "body": "Body", "deliveredAt": "2026-02-01T09:30:00Z", "readAt": "2026-02-01T09:31:00Z"}]
        """)
        let decoded = try exportService.decodeFromJSON(data: valid)
        #expect(decoded.settings == ExportSettings(selectedTheme: "Teal", daySwitchHour: 3, notificationsEnabled: false))
        #expect(decoded.notificationHistory.count == 1)
        #expect(decoded.notificationHistory.first?.habitId == "11111111-1111-4111-8111-111111111111")
    }

    @Test @MainActor func pendingWidgetToggleIsExportedAfterActivationReconciliation() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tally-export-widget-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let sourceSuite = "ExportServiceTests-widget-source-\(UUID().uuidString)"
        let destSuite = "ExportServiceTests-widget-dest-\(UUID().uuidString)"
        let sourceDefaults = UserDefaults(suiteName: sourceSuite)!
        let destDefaults = UserDefaults(suiteName: destSuite)!
        defer {
            sourceDefaults.removePersistentDomain(forName: sourceSuite)
            destDefaults.removePersistentDomain(forName: destSuite)
        }
        sourceDefaults.set("Purple", forKey: "selectedTheme")
        sourceDefaults.set(0, forKey: "daySwitchHour")

        let sourceContainer = try makeInMemoryContainer()
        let sourceContext = sourceContainer.mainContext
        let habit = Habit(name: "Hydrate", icon: "drop.fill", colorHex: "#4FC3F7", frequency: .daily, dailyTarget: 2, sortOrder: 0)
        sourceContext.insert(habit)
        try sourceContext.save()

        let now = fixedDate("2026-12-27T12:00:00Z")
        var snapshot = WidgetSnapshotPublisher.makeSnapshot(
            habits: [habit],
            now: now,
            daySwitchHour: 0,
            themeRaw: "Purple"
        )
        snapshot = try #require(snapshot.toggling(habitID: habit.id, at: now))
        snapshot = try #require(snapshot.toggling(habitID: habit.id, at: now))
        #expect(snapshot.pendingToggles?.count == 2)
        #expect(TallyWidgetStore.save(snapshot, to: directory))

        #expect(WidgetSnapshotPublisher.reconcilePendingToggles(context: sourceContext, now: now, containerURL: directory))
        let refreshed = try sourceContext.fetch(FetchDescriptor<Habit>())
        let sourceInbox = NotificationInbox(defaults: sourceDefaults)
        let data = try exportService.exportToJSON(habits: refreshed, defaults: sourceDefaults, inbox: sourceInbox)
        let decoded = try exportService.decodeFromJSON(data: data)

        let destContainer = try makeInMemoryContainer()
        let destContext = destContainer.mainContext
        let destInbox = NotificationInbox(defaults: destDefaults)
        exportService.applyImport(decoded, to: [], context: destContext, defaults: destDefaults, inbox: destInbox)

        let restored = try #require(try destContext.fetch(FetchDescriptor<Habit>()).first)
        #expect(restored.entries.count == 1)
        let entry = try #require(restored.entries.first)
        #expect(entry.count == 2)
        #expect(entry.completed)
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

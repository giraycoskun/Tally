//
//  SyncServiceTests.swift
//  TallyTests
//

import Testing
import Foundation
import SwiftData
@testable import Tally

@MainActor
final class MemorySyncAccountStore: SyncAccountStoring {
    var account: SyncAccount?

    func load() throws -> SyncAccount? {
        account
    }

    func save(_ account: SyncAccount) throws {
        self.account = account
    }

    func delete() throws {
        account = nil
    }
}

@Suite(.serialized)
@MainActor
struct SyncServiceTests {
    private func baseDate() -> Date {
        Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) - 1000)
    }

    private func makeStateStore() -> (SyncStateStore, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("sync-state.json")
        return (SyncStateStore(fileURL: url), directory)
    }

    private func makeDefaults() -> (UserDefaults, String) {
        let name = "SyncServiceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (defaults, name)
    }

    private func makeContext() throws -> (ModelContainer, ModelContext) {
        let schema = Schema([Habit.self, HabitEntry.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        return (container, container.mainContext)
    }

    private func authResponse(userId: String, username: String, token: String = "TOKEN", syncCode: String? = nil) -> SyncAuthResponse {
        SyncAuthResponse(
            user: .init(id: userId, username: username),
            session: .init(id: "session-1", token: token, expiresAt: "2027-12-31T00:00:00.000Z"),
            syncCode: syncCode
        )
    }

    private func httpResponse(_ request: URLRequest, data: Data, status: Int = 200) -> (Data, URLResponse) {
        let url = request.url ?? URL(string: "http://127.0.0.1:3000")!
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: nil,
            headerFields: ["content-type": "application/json"]
        )!
        return (data, response)
    }

    private func encodeAuth(_ response: SyncAuthResponse) throws -> Data {
        try SyncJSON.encoder().encode(response)
    }

    private func encodeSync(_ response: SyncResponse) throws -> Data {
        try SyncJSON.encoder().encode(response)
    }

    private func habitData(id: String, name: String, createdAt: Date) -> SyncHabitData {
        SyncHabitData(
            id: id,
            name: name,
            icon: "book.fill",
            colorHex: "#4CAF50",
            createdAt: createdAt,
            frequency: "Daily",
            targetPerWeek: 7,
            dailyTarget: 1,
            sortOrder: 0,
            reminderEnabled: false,
            reminderType: "Single",
            reminderTime: nil,
            reminderTimes: [],
            periodicStartTime: nil,
            periodicEndTime: nil,
            periodicIntervalHours: 2
        )
    }

    private func makeHabitRecord(id: UUID, name: String, createdAt: Date, updatedAt: Date) -> SyncHabitRecord {
        let normalized = SyncID.normalize(id)
        return SyncHabitRecord(
            id: normalized,
            updatedAt: updatedAt,
            deleted: false,
            data: habitData(id: normalized, name: name, createdAt: createdAt)
        )
    }

    private func makeEntryRecord(id: UUID, habitId: UUID, date: Date, updatedAt: Date) -> SyncEntryRecord {
        let normalized = SyncID.normalize(id)
        return SyncEntryRecord(
            id: normalized,
            updatedAt: updatedAt,
            deleted: false,
            data: SyncEntryData(
                id: normalized,
                habitId: SyncID.normalize(habitId),
                date: date,
                completed: true,
                count: 1
            )
        )
    }

    private func insertHabit(
        id: UUID,
        name: String,
        updatedAt: Date,
        context: ModelContext
    ) -> Habit {
        let habit = Habit(name: name, icon: "book.fill", colorHex: "#4CAF50")
        habit.id = id
        habit.createdAt = updatedAt
        habit.updatedAt = updatedAt
        context.insert(habit)
        return habit
    }

    private func insertEntry(
        id: UUID,
        date: Date,
        habit: Habit,
        updatedAt: Date,
        context: ModelContext
    ) -> HabitEntry {
        let entry = HabitEntry(date: date, completed: true, count: 1)
        entry.id = id
        entry.updatedAt = updatedAt
        entry.habit = habit
        habit.entries.append(entry)
        context.insert(entry)
        return entry
    }

    @Test func stateStorePersistsTombstonesAndClearsThem() throws {
        let (store, directory) = makeStateStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let habitId = UUID()
        let entryId = UUID()
        let date = baseDate()

        store.recordTombstone(entity: "habit", id: habitId, at: date)
        store.recordTombstone(entity: "entry", id: entryId, at: date.addingTimeInterval(5))

        let reloaded = SyncStateStore(fileURL: store.fileURL)
        #expect(reloaded.state.tombstones.count == 2)
        #expect(reloaded.state.tombstones.contains { $0.entity == "habit" && $0.id == SyncID.normalize(habitId) })

        reloaded.clearTombstones(habitIds: [habitId], entryIds: [entryId])
        let cleared = SyncStateStore(fileURL: store.fileURL)
        #expect(cleared.state.tombstones.isEmpty)
    }

    @Test func signInMergesLocalAndRemoteDataThenPushesOnlyChangesAndDeletes() async throws {
        let (container, context) = try makeContext()
        defer { _ = container }
        let (stateStore, directory) = makeStateStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let accountStore = MemorySyncAccountStore()

        let localHabitId = UUID()
        let localEntryId = UUID()
        let remoteHabitId = UUID()
        let remoteEntryId = UUID()
        let now = baseDate()
        let localHabit = insertHabit(id: localHabitId, name: "Local", updatedAt: now, context: context)
        _ = insertEntry(id: localEntryId, date: now, habit: localHabit, updatedAt: now, context: context)
        try context.save()

        let remoteHabitRecord = makeHabitRecord(id: remoteHabitId, name: "Remote", createdAt: now, updatedAt: now.addingTimeInterval(10))
        let remoteEntryRecord = makeEntryRecord(id: remoteEntryId, habitId: remoteHabitId, date: now, updatedAt: now.addingTimeInterval(10))

        var syncRequests: [SyncRequest] = []
        var callIndex = 0

        let service = SyncService(
            stateStore: stateStore,
            accountStore: accountStore,
            transport: { request in
                let path = request.url?.path ?? ""
                if path == "/api/auth/login" {
                    return self.httpResponse(request, data: try self.encodeAuth(self.authResponse(userId: "user-a", username: "alice")))
                }
                #expect(path == "/api/sync")
                let body = try #require(request.httpBody)
                let decoded = try SyncJSON.decoder().decode(SyncRequest.self, from: body)
                syncRequests.append(decoded)
                callIndex += 1
                if callIndex == 1 {
                    #expect(decoded.since == 0)
                    #expect(decoded.changes.habits.contains { $0.id == SyncID.normalize(localHabitId) && !$0.deleted })
                    #expect(decoded.changes.entries.contains { $0.id == SyncID.normalize(localEntryId) && !$0.deleted })
                    let response = SyncResponse(
                        revision: 1,
                        serverTime: nil,
                        applied: decoded.changes.habits.count + decoded.changes.entries.count,
                        conflicts: 0,
                        changes: SyncChangeSet(
                            habits: decoded.changes.habits + [remoteHabitRecord],
                            entries: decoded.changes.entries + [remoteEntryRecord]
                        )
                    )
                    return self.httpResponse(request, data: try self.encodeSync(response))
                }
                if callIndex == 2 {
                    #expect(decoded.since == 1)
                    #expect(decoded.changes.habits.isEmpty)
                    #expect(decoded.changes.entries.count == 1)
                    let response = SyncResponse(
                        revision: 2,
                        serverTime: nil,
                        applied: decoded.changes.entries.count,
                        conflicts: 0,
                        changes: decoded.changes
                    )
                    return self.httpResponse(request, data: try self.encodeSync(response))
                }
                #expect(decoded.since == 2)
                let deletedHabit = SyncHabitRecord(id: SyncID.normalize(remoteHabitId), updatedAt: now.addingTimeInterval(20), deleted: true, data: nil)
                let deletedEntry = SyncEntryRecord(id: SyncID.normalize(remoteEntryId), updatedAt: now.addingTimeInterval(20), deleted: true, data: nil)
                let response = SyncResponse(
                    revision: 3,
                    serverTime: nil,
                    applied: 0,
                    conflicts: 0,
                    changes: SyncChangeSet(habits: [deletedHabit], entries: [deletedEntry])
                )
                return self.httpResponse(request, data: try self.encodeSync(response))
            },
            defaults: defaults
        )

        try await service.signIn(username: "alice", syncCode: "TALLY-TEST", serverURL: "http://127.0.0.1:3000", context: context)

        #expect(service.account?.username == "alice")
        #expect(accountStore.account?.userId == "user-a")
        #expect(service.requiresAccountReplacement == false)
        #expect(service.errorMessage == nil)

        var habits = try context.fetch(FetchDescriptor<Habit>())
        #expect(Set(habits.map(\.name)) == Set(["Local", "Remote"]))
        #expect(stateStore.state.userId == "user-a")
        #expect(stateStore.state.cursor == 1)
        #expect(stateStore.state.habits[SyncID.normalize(localHabitId)] != nil)
        #expect(stateStore.state.habits[SyncID.normalize(remoteHabitId)] != nil)
        #expect(stateStore.state.entries[SyncID.normalize(localEntryId)] != nil)
        #expect(stateStore.state.entries[SyncID.normalize(remoteEntryId)] != nil)

        let local = try #require(habits.first { $0.id == localHabitId })
        local.toggleCompletion(for: now.addingTimeInterval(86_400), context: context)
        try context.save()

        await service.syncNow(context: context)
        #expect(syncRequests.count == 2)
        #expect(stateStore.state.cursor == 2)

        await service.syncNow(context: context)
        #expect(syncRequests.count == 3)
        #expect(stateStore.state.cursor == 3)

        habits = try context.fetch(FetchDescriptor<Habit>())
        #expect(habits.map(\.name) == ["Local"])
        let entries = try context.fetch(FetchDescriptor<HabitEntry>())
        #expect(entries.allSatisfy { $0.habit?.id == localHabitId })
        #expect(stateStore.state.habits[SyncID.normalize(remoteHabitId)] == nil)
        #expect(stateStore.state.entries[SyncID.normalize(remoteEntryId)] == nil)
    }

    @Test func conflictResolutionKeepsNewerLocalAndAcceptsNewerRemote() async throws {
        let (container, context) = try makeContext()
        defer { _ = container }
        let (stateStore, directory) = makeStateStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let accountStore = MemorySyncAccountStore()
        let habitId = UUID()
        let base = baseDate()
        stateStore.replaceState(SyncState(
            version: 1,
            userId: "user-a",
            cursor: 1,
            habits: [SyncID.normalize(habitId): base],
            entries: [:],
            tombstones: [],
            lastSyncedAt: base
        ))
        let habit = insertHabit(id: habitId, name: "Local Newer", updatedAt: base.addingTimeInterval(50), context: context)
        try context.save()

        var phase = 0
        let service = SyncService(
            stateStore: stateStore,
            accountStore: accountStore,
            transport: { request in
                let path = request.url?.path ?? ""
                if path == "/api/auth/login" {
                    return self.httpResponse(request, data: try self.encodeAuth(self.authResponse(userId: "user-a", username: "alice")))
                }
                let body = try #require(request.httpBody)
                let decoded = try SyncJSON.decoder().decode(SyncRequest.self, from: body)
                if phase == 0 {
                    // The remote edit is older than the local edit; it must not overwrite local data.
                    let remoteOlder = self.makeHabitRecord(id: habitId, name: "Remote Older", createdAt: base, updatedAt: base.addingTimeInterval(10))
                    let response = SyncResponse(
                        revision: 2,
                        serverTime: nil,
                        applied: 0,
                        conflicts: 0,
                        changes: SyncChangeSet(habits: [remoteOlder], entries: [])
                    )
                    phase = 1
                    return self.httpResponse(request, data: try self.encodeSync(response))
                }
                if phase == 1 {
                    // Next sync should push the kept local edit, and the server accepts it.
                    #expect(decoded.changes.habits.contains { $0.id == SyncID.normalize(habitId) && $0.data?.name == "Local Newer" })
                    #expect(decoded.changes.habits.first?.updatedAt == base.addingTimeInterval(50))
                    let pushed = decoded.changes.habits.first!
                    let response = SyncResponse(
                        revision: 3,
                        serverTime: nil,
                        applied: 1,
                        conflicts: 0,
                        changes: SyncChangeSet(habits: [pushed], entries: [])
                    )
                    phase = 2
                    return self.httpResponse(request, data: try self.encodeSync(response))
                }
                // A newer remote edit wins on the final sync.
                let remoteNewer = self.makeHabitRecord(id: habitId, name: "Remote Newer", createdAt: base, updatedAt: base.addingTimeInterval(100))
                let response = SyncResponse(
                    revision: 4,
                    serverTime: nil,
                    applied: 0,
                    conflicts: 0,
                    changes: SyncChangeSet(habits: [remoteNewer], entries: [])
                )
                return self.httpResponse(request, data: try self.encodeSync(response))
            },
            defaults: defaults
        )

        try await service.signIn(username: "alice", syncCode: "TALLY-TEST", serverURL: "http://127.0.0.1:3000", context: context)
        var fetched = try #require(try context.fetch(FetchDescriptor<Habit>()).first)
        #expect(fetched.name == "Local Newer")
        #expect(fetched.updatedAt == base.addingTimeInterval(50))
        #expect(stateStore.state.habits[SyncID.normalize(habitId)] == base)

        await service.syncNow(context: context)
        #expect(phase == 2)
        #expect(stateStore.state.habits[SyncID.normalize(habitId)] == base.addingTimeInterval(50))

        await service.syncNow(context: context)
        fetched = try #require(try context.fetch(FetchDescriptor<Habit>()).first)
        #expect(fetched.name == "Remote Newer")
        #expect(fetched.updatedAt == base.addingTimeInterval(100))
        #expect(stateStore.state.habits[SyncID.normalize(habitId)] == base.addingTimeInterval(100))
    }

    @Test func accountMismatchPausesSyncAndReplacementIsExplicit() async throws {
        let (container, context) = try makeContext()
        defer { _ = container }
        let (stateStore, directory) = makeStateStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let accountStore = MemorySyncAccountStore()
        let localHabitId = UUID()
        let bobHabitId = UUID()
        let base = baseDate()
        stateStore.replaceState(SyncState(
            version: 1,
            userId: "user-a",
            cursor: 3,
            habits: [SyncID.normalize(localHabitId): base],
            entries: [:],
            tombstones: [],
            lastSyncedAt: base
        ))
        _ = insertHabit(id: localHabitId, name: "Alice Local", updatedAt: base, context: context)
        try context.save()

        var syncCallCount = 0
        var replaceRequest: SyncRequest?
        let bobRecord = makeHabitRecord(id: bobHabitId, name: "Bob Habit", createdAt: base, updatedAt: base.addingTimeInterval(20))
        let service = SyncService(
            stateStore: stateStore,
            accountStore: accountStore,
            transport: { request in
                let path = request.url?.path ?? ""
                if path == "/api/auth/login" {
                    return self.httpResponse(request, data: try self.encodeAuth(self.authResponse(userId: "user-b", username: "bob")))
                }
                let body = try #require(request.httpBody)
                let decoded = try SyncJSON.decoder().decode(SyncRequest.self, from: body)
                if decoded.since == 0 {
                    replaceRequest = decoded
                    let response = SyncResponse(
                        revision: 4,
                        serverTime: nil,
                        applied: 0,
                        conflicts: 0,
                        changes: SyncChangeSet(habits: [bobRecord], entries: [])
                    )
                    return self.httpResponse(request, data: try self.encodeSync(response))
                }
                syncCallCount += 1
                let response = SyncResponse(revision: 9, serverTime: nil, applied: 0, conflicts: 0, changes: SyncChangeSet(habits: [], entries: []))
                return self.httpResponse(request, data: try self.encodeSync(response))
            },
            defaults: defaults
        )

        try await service.signIn(username: "bob", syncCode: "TALLY-BOB", serverURL: "http://127.0.0.1:3000", context: context)
        #expect(syncCallCount == 0)
        #expect(service.requiresAccountReplacement == true)
        var habits = try context.fetch(FetchDescriptor<Habit>())
        #expect(habits.map(\.name) == ["Alice Local"])
        #expect(stateStore.state.userId == "user-a")

        await service.replaceLocalDataWithAccount(context: context)
        #expect(replaceRequest?.since == 0)
        #expect(replaceRequest?.changes.habits.isEmpty == true)
        #expect(service.requiresAccountReplacement == false)
        habits = try context.fetch(FetchDescriptor<Habit>())
        #expect(habits.map(\.name) == ["Bob Habit"])
        #expect(stateStore.state.userId == "user-b")
        #expect(stateStore.state.cursor == 4)
        #expect(stateStore.state.habits[SyncID.normalize(bobHabitId)] != nil)
        #expect(stateStore.state.habits[SyncID.normalize(localHabitId)] == nil)
    }

    @Test func localDeletionSendsTombstoneAndClearsItAfterSync() async throws {
        let (container, context) = try makeContext()
        defer { _ = container }
        let (stateStore, directory) = makeStateStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let accountStore = MemorySyncAccountStore()
        let habitId = UUID()
        let base = baseDate()
        stateStore.replaceState(SyncState(
            version: 1,
            userId: "user-a",
            cursor: 1,
            habits: [SyncID.normalize(habitId): base],
            entries: [:],
            tombstones: [],
            lastSyncedAt: base
        ))
        let habit = insertHabit(id: habitId, name: "Delete Me", updatedAt: base, context: context)
        try context.save()
        stateStore.recordHabitDeletion(habit)
        context.delete(habit)
        try context.save()

        var pushedDeletion: SyncHabitRecord?
        let service = SyncService(
            stateStore: stateStore,
            accountStore: accountStore,
            transport: { request in
                let path = request.url?.path ?? ""
                if path == "/api/auth/login" {
                    return self.httpResponse(request, data: try self.encodeAuth(self.authResponse(userId: "user-a", username: "alice")))
                }
                let body = try #require(request.httpBody)
                let decoded = try SyncJSON.decoder().decode(SyncRequest.self, from: body)
                pushedDeletion = decoded.changes.habits.first { $0.deleted && $0.id == SyncID.normalize(habitId) }
                let response = SyncResponse(
                    revision: 2,
                    serverTime: nil,
                    applied: 1,
                    conflicts: 0,
                    changes: decoded.changes
                )
                return self.httpResponse(request, data: try self.encodeSync(response))
            },
            defaults: defaults
        )

        try await service.signIn(username: "alice", syncCode: "TALLY-TEST", serverURL: "http://127.0.0.1:3000", context: context)
        #expect(pushedDeletion != nil)
        #expect(stateStore.state.tombstones.isEmpty)
        #expect(stateStore.state.habits[SyncID.normalize(habitId)] == nil)
    }
}

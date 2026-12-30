//
//  SyncService.swift
//  Tally
//

import Foundation
import SwiftData
import Combine

enum SyncError: LocalizedError, Equatable {
    case invalidServerURL
    case unreachable
    case invalidResponse
    case invalidRequest
    case authenticationFailed
    case registrationDisabled
    case usernameUnavailable
    case rateLimited
    case serverError(status: Int, code: String?)
    case accountMismatch(existingUserId: String)
    case localSaveFailed

    var errorDescription: String? {
        switch self {
        case .invalidServerURL:
            return "Enter a valid http:// or https:// server URL."
        case .unreachable:
            return "Sync server is unreachable. Check the server URL and connection."
        case .invalidResponse:
            return "The sync server returned an invalid response."
        case .invalidRequest:
            return "The server rejected the request. Check the username and server URL."
        case .authenticationFailed:
            return "Username or sync code is incorrect."
        case .registrationDisabled:
            return "Registration is disabled on this server."
        case .usernameUnavailable:
            return "Username is unavailable."
        case .rateLimited:
            return "Too many attempts. Try again later."
        case .serverError(let status, _):
            return "Sync server error (\(status))."
        case .accountMismatch:
            return "This device's local data belongs to a different sync account."
        case .localSaveFailed:
            return "Could not save synced data on this device."
        }
    }
}

struct SyncRunSummary {
    let revision: Int
    let applied: Int
    let conflicts: Int
    let pulled: Int
    let lastSyncedAt: Date

    var message: String {
        if applied == 0 && conflicts == 0 {
            return pulled > 0 ? "Synced. \(pulled) change(s) received." : "Up to date."
        }
        var parts: [String] = ["\(applied) change(s) sent"]
        if conflicts > 0 {
            parts.append("\(conflicts) conflict(s) resolved")
        }
        return "Synced. " + parts.joined(separator: ", ") + "."
    }
}

@MainActor
final class SyncService: ObservableObject {
    static let shared = SyncService()

    private static let serverURLDefaultsKey = "syncServerURL"
    private static let accountInstalledKey = "syncAccountInstalled_v1"

    @Published private(set) var account: SyncAccount?
    @Published private(set) var isSyncing = false
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var statusMessage: String?
    @Published private(set) var errorMessage: String?
    @Published private(set) var requiresAccountReplacement = false
    @Published private(set) var lastServerURL: String

    typealias SyncTransport = (URLRequest) async throws -> (Data, URLResponse)

    private let stateStore: SyncStateStore
    private let accountStore: SyncAccountStoring
    private let urlSession: URLSession
    private let transport: SyncTransport?
    private let defaults: UserDefaults

    init(
        stateStore: SyncStateStore? = nil,
        accountStore: SyncAccountStoring? = nil,
        urlSession: URLSession = .shared,
        transport: SyncTransport? = nil,
        defaults: UserDefaults = .standard
    ) {
        let resolvedStateStore = stateStore ?? SyncStateStore.shared
        let resolvedAccountStore = accountStore ?? KeychainSyncAccountStore()
        self.stateStore = resolvedStateStore
        self.accountStore = resolvedAccountStore
        self.urlSession = urlSession
        self.transport = transport
        self.defaults = defaults
        self.lastServerURL = defaults.string(forKey: Self.serverURLDefaultsKey) ?? ""
        if defaults.bool(forKey: Self.accountInstalledKey) {
            self.account = try? resolvedAccountStore.load()
        } else {
            self.account = nil
            try? resolvedAccountStore.delete()
        }
        self.lastSyncedAt = resolvedStateStore.state.lastSyncedAt
    }

    var hasAccount: Bool {
        account != nil
    }

    func createAccount(username: String, serverURL: String, context: ModelContext) async throws -> String {
        let baseURL = try normalizedServerURL(serverURL)
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = SyncAuthRequest(
            username: trimmedUsername,
            deviceId: SyncDeviceIdentity.deviceId(defaults: defaults),
            deviceName: SyncDeviceIdentity.deviceName
        )
        let response: SyncAuthResponse = try await send(
            baseURL: baseURL,
            path: "api/auth/register",
            method: "POST",
            bodyData: try encodeBody(body),
            token: nil,
            responseType: SyncAuthResponse.self
        )
        guard let syncCode = response.syncCode else {
            throw SyncError.invalidResponse
        }
        let newAccount = try saveAccount(from: response, baseURL: baseURL)
        await syncNow(context: context)
        return syncCode
    }

    func signIn(username: String, syncCode: String, serverURL: String, context: ModelContext) async throws {
        let baseURL = try normalizedServerURL(serverURL)
        let body = SyncLoginRequest(
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            syncCode: syncCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
            deviceId: SyncDeviceIdentity.deviceId(defaults: defaults),
            deviceName: SyncDeviceIdentity.deviceName
        )
        let response: SyncAuthResponse = try await send(
            baseURL: baseURL,
            path: "api/auth/login",
            method: "POST",
            bodyData: try encodeBody(body),
            token: nil,
            responseType: SyncAuthResponse.self
        )
        _ = try saveAccount(from: response, baseURL: baseURL)
        await syncNow(context: context)
    }

    func disconnect(forceLocal: Bool = false) async throws {
        guard let account else { return }
        if !forceLocal, let baseURL = account.baseURL {
            do {
                let _: SyncLogoutResponse = try await send(
                    baseURL: baseURL,
                    path: "api/auth/logout",
                    method: "POST",
                    bodyData: try encodeBody([String: String]()),
                    token: account.sessionToken,
                    responseType: SyncLogoutResponse.self
                )
            } catch SyncError.authenticationFailed {
                // The session is already invalid on the server, so local cleanup can proceed.
            } catch let error as SyncError {
                if !forceLocal {
                    throw error
                }
            } catch {
                if !forceLocal {
                    throw SyncError.unreachable
                }
            }
        }
        try accountStore.delete()
        defaults.removeObject(forKey: Self.accountInstalledKey)
        self.account = nil
        self.requiresAccountReplacement = false
        self.errorMessage = nil
        self.statusMessage = "Disconnected. Local data stays on this device."
        self.lastSyncedAt = nil
    }

    func syncIfConnected(context: ModelContext) async {
        guard account != nil else { return }
        await syncNow(context: context)
    }

    func syncNow(context: ModelContext) async {
        guard let account else { return }
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        errorMessage = nil
        do {
            let summary = try await performSync(account: account, context: context)
            lastSyncedAt = summary.lastSyncedAt
            statusMessage = summary.message
            requiresAccountReplacement = false
        } catch SyncError.accountMismatch {
            requiresAccountReplacement = true
            errorMessage = nil
            statusMessage = "Sync paused: local data belongs to another account."
        } catch SyncError.authenticationFailed {
            errorMessage = "Your sync session has expired. Sign in again."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func replaceLocalDataWithAccount(context: ModelContext) async {
        guard let account else { return }
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        errorMessage = nil
        do {
            let summary = try await performReplace(account: account, context: context)
            lastSyncedAt = summary.lastSyncedAt
            statusMessage = "Local data replaced with account data."
            requiresAccountReplacement = false
        } catch SyncError.authenticationFailed {
            errorMessage = "Your sync session has expired. Sign in again."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveAccount(from response: SyncAuthResponse, baseURL: URL) throws -> SyncAccount {
        let serverURL = baseURL.absoluteString.replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
        let newAccount = SyncAccount(
            userId: response.user.id,
            username: response.user.username,
            sessionId: response.session.id,
            sessionToken: response.session.token,
            expiresAt: response.session.expiresAt,
            serverURL: serverURL,
            connectedAt: Date()
        )
        try accountStore.save(newAccount)
        defaults.set(true, forKey: Self.accountInstalledKey)
        defaults.set(serverURL, forKey: Self.serverURLDefaultsKey)
        account = newAccount
        lastServerURL = serverURL
        requiresAccountReplacement = false
        errorMessage = nil
        if stateStore.state.userId == newAccount.userId {
            lastSyncedAt = stateStore.state.lastSyncedAt
        } else {
            lastSyncedAt = nil
        }
        return newAccount
    }

    private func normalizedServerURL(_ rawValue: String) throws -> URL {
        guard let url = SyncServerURL.normalized(rawValue) else {
            throw SyncError.invalidServerURL
        }
        return url
    }

    private func encodeBody<T: Encodable>(_ value: T) throws -> Data {
        do {
            return try SyncJSON.encoder().encode(value)
        } catch {
            throw SyncError.invalidResponse
        }
    }

    private func send<Response: Decodable>(
        baseURL: URL,
        path: String,
        method: String,
        bodyData: Data?,
        token: String?,
        responseType: Response.Type
    ) async throws -> Response {
        var request = URLRequest(url: SyncServerURL.endpoint(baseURL, path: path))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "authorization")
        }
        request.httpBody = bodyData

        let data: Data
        let response: URLResponse
        do {
            if let transport {
                (data, response) = try await transport(request)
            } else {
                (data, response) = try await urlSession.data(for: request)
            }
        } catch {
            throw SyncError.unreachable
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw SyncError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let payload = try? SyncJSON.decoder().decode(SyncErrorPayload.self, from: data)
            switch httpResponse.statusCode {
            case 400:
                throw SyncError.invalidRequest
            case 401:
                throw SyncError.authenticationFailed
            case 403 where payload?.error == "registration_disabled":
                throw SyncError.registrationDisabled
            case 409:
                throw SyncError.usernameUnavailable
            case 429:
                throw SyncError.rateLimited
            default:
                throw SyncError.serverError(status: httpResponse.statusCode, code: payload?.error)
            }
        }
        do {
            return try SyncJSON.decoder().decode(Response.self, from: data)
        } catch {
            throw SyncError.invalidResponse
        }
    }

    // MARK: - Sync algorithm

    private struct PushedChanges {
        var habits: [SyncHabitRecord]
        var entries: [SyncEntryRecord]
        var tombstones: [SyncTombstone]
    }

    private func habitVersion(_ habit: Habit) -> Date {
        SyncTimestamp.truncated(habit.updatedAt ?? habit.createdAt)
    }

    private func entryVersion(_ entry: HabitEntry) -> Date {
        SyncTimestamp.truncated(entry.updatedAt ?? entry.date)
    }

    private func latestDate(_ first: Date?, _ second: Date?) -> Date? {
        switch (first, second) {
        case (let a?, let b?):
            return max(a, b)
        case (let a?, nil):
            return a
        case (nil, let b?):
            return b
        case (nil, nil):
            return nil
        }
    }

    private func buildChanges(baseState: SyncState, context: ModelContext) throws -> PushedChanges {
        let habits = try context.fetch(FetchDescriptor<Habit>())
        let entries = try context.fetch(FetchDescriptor<HabitEntry>())
        var entryHabitIds: [UUID: UUID] = [:]
        for habit in habits {
            for entry in habit.entries {
                entryHabitIds[entry.id] = habit.id
            }
        }

        var habitRecords: [SyncHabitRecord] = []
        var entryRecords: [SyncEntryRecord] = []
        var tombstones = baseState.tombstones
        var tombstoneKeys = Set(tombstones.map(\SyncTombstone.key))
        var localHabitIds = Set<String>()
        var localEntryIds = Set<String>()

        for habit in habits {
            let id = SyncID.normalize(habit.id)
            localHabitIds.insert(id)
            let version = habitVersion(habit)
            if baseState.habits[id] != version {
                let data = SyncHabitData(
                    id: id,
                    name: habit.name,
                    icon: habit.icon,
                    colorHex: habit.colorHex,
                    createdAt: habit.createdAt,
                    frequency: habit.frequency.rawValue,
                    targetPerWeek: habit.targetPerWeek,
                    dailyTarget: habit.dailyTarget,
                    sortOrder: habit.sortOrder,
                    reminderEnabled: habit.reminderEnabled,
                    reminderType: habit.reminderType.rawValue,
                    reminderTime: habit.reminderTime,
                    reminderTimes: habit.reminderTimes,
                    periodicStartTime: habit.periodicStartTime,
                    periodicEndTime: habit.periodicEndTime,
                    periodicIntervalHours: habit.periodicIntervalHours
                )
                habitRecords.append(SyncHabitRecord(id: id, updatedAt: version, deleted: false, data: data))
            }
        }

        for entry in entries {
            guard let habitId = entryHabitIds[entry.id] else { continue }
            let id = SyncID.normalize(entry.id)
            localEntryIds.insert(id)
            let version = entryVersion(entry)
            if baseState.entries[id] != version {
                let data = SyncEntryData(
                    id: id,
                    habitId: SyncID.normalize(habitId),
                    date: entry.date,
                    completed: entry.completed,
                    count: entry.count
                )
                entryRecords.append(SyncEntryRecord(id: id, updatedAt: version, deleted: false, data: data))
            }
        }

        let fallbackDate = SyncTimestamp.now()
        for id in baseState.habits.keys where !localHabitIds.contains(id) {
            let key = "habit:\(id)"
            if !tombstoneKeys.contains(key) {
                tombstones.append(SyncTombstone(entity: "habit", id: id, updatedAt: fallbackDate))
                tombstoneKeys.insert(key)
            }
        }
        for id in baseState.entries.keys where !localEntryIds.contains(id) {
            let key = "entry:\(id)"
            if !tombstoneKeys.contains(key) {
                tombstones.append(SyncTombstone(entity: "entry", id: id, updatedAt: fallbackDate))
                tombstoneKeys.insert(key)
            }
        }

        for tombstone in tombstones {
            let recordID = SyncID.normalize(tombstone.id)
            if tombstone.entity == "habit" {
                habitRecords.append(SyncHabitRecord(id: recordID, updatedAt: tombstone.updatedAt, deleted: true, data: nil))
            } else {
                entryRecords.append(SyncEntryRecord(id: recordID, updatedAt: tombstone.updatedAt, deleted: true, data: nil))
            }
        }

        return PushedChanges(habits: habitRecords, entries: entryRecords, tombstones: tombstones)
    }

    private func performSync(account: SyncAccount, context: ModelContext) async throws -> SyncRunSummary {
        let baseState = stateStore.state
        if let existingUserId = baseState.userId, existingUserId != account.userId {
            throw SyncError.accountMismatch(existingUserId: existingUserId)
        }
        guard let baseURL = account.baseURL else {
            throw SyncError.invalidServerURL
        }
        let changes = try buildChanges(baseState: baseState, context: context)
        let body = SyncRequest(
            since: baseState.cursor,
            deviceId: SyncDeviceIdentity.deviceId(defaults: defaults),
            changes: SyncChangeSet(habits: changes.habits, entries: changes.entries)
        )
        let response: SyncResponse = try await send(
            baseURL: baseURL,
            path: "api/sync",
            method: "POST",
            bodyData: try encodeBody(body),
            token: account.sessionToken,
            responseType: SyncResponse.self
        )
        return try applyResponse(response, baseState: baseState, account: account, pushed: changes.tombstones, context: context)
    }

    private func applyResponse(
        _ response: SyncResponse,
        baseState: SyncState,
        account: SyncAccount,
        pushed: [SyncTombstone],
        context: ModelContext
    ) throws -> SyncRunSummary {
        let allHabits = try context.fetch(FetchDescriptor<Habit>())
        let allEntries = try context.fetch(FetchDescriptor<HabitEntry>())
        var habitsById: [String: Habit] = [:]
        for habit in allHabits {
            habitsById[SyncID.normalize(habit.id)] = habit
        }
        var entriesById: [String: HabitEntry] = [:]
        for entry in allEntries {
            entriesById[SyncID.normalize(entry.id)] = entry
        }
        let currentState = stateStore.state
        var tombstonesByKey: [String: SyncTombstone] = [:]
        for tombstone in currentState.tombstones {
            tombstonesByKey[tombstone.key] = tombstone
        }
        var removedTombstoneKeys = Set<String>()
        var snapshotHabits = baseState.habits
        var snapshotEntries = baseState.entries

        func removeTombstone(key: String, maxDate: Date) {
            if let existing = tombstonesByKey[key], existing.updatedAt <= maxDate {
                removedTombstoneKeys.insert(key)
                tombstonesByKey.removeValue(forKey: key)
            }
        }

        for record in response.changes.habits {
            let id = SyncID.normalize(record.id)
            let existing = habitsById[id]
            let tombstone = tombstonesByKey["habit:\(id)"]
            let localVersion = latestDate(existing.map(habitVersion), tombstone?.updatedAt)
            if let localVersion, localVersion > record.updatedAt {
                continue
            }
            if record.deleted {
                if let existing {
                    let entryKeys = existing.entries.map { SyncID.normalize($0.id) }
                    for entryKey in entryKeys {
                        snapshotEntries.removeValue(forKey: entryKey)
                        removeTombstone(key: "entry:\(entryKey)", maxDate: record.updatedAt)
                        entriesById.removeValue(forKey: entryKey)
                    }
                    context.delete(existing)
                    habitsById.removeValue(forKey: id)
                }
                removeTombstone(key: "habit:\(id)", maxDate: record.updatedAt)
                snapshotHabits.removeValue(forKey: id)
            } else if let data = record.data {
                if let existing {
                    applyHabitData(data, to: existing, updatedAt: record.updatedAt)
                } else {
                    let habit = makeHabit(data, updatedAt: record.updatedAt, context: context)
                    habitsById[id] = habit
                }
                removeTombstone(key: "habit:\(id)", maxDate: .distantFuture)
                snapshotHabits[id] = record.updatedAt
            }
        }

        for record in response.changes.entries {
            let id = SyncID.normalize(record.id)
            let existing = entriesById[id]
            let tombstone = tombstonesByKey["entry:\(id)"]
            let localVersion = latestDate(existing.map(entryVersion), tombstone?.updatedAt)
            if let localVersion, localVersion > record.updatedAt {
                continue
            }
            if record.deleted {
                if let existing {
                    detachEntry(existing)
                    context.delete(existing)
                    entriesById.removeValue(forKey: id)
                }
                removeTombstone(key: "entry:\(id)", maxDate: record.updatedAt)
                snapshotEntries.removeValue(forKey: id)
            } else if let data = record.data {
                let habitId = SyncID.normalize(data.habitId)
                guard let habit = habitsById[habitId] else {
                    if let existing {
                        detachEntry(existing)
                        context.delete(existing)
                        entriesById.removeValue(forKey: id)
                    }
                    snapshotEntries.removeValue(forKey: id)
                    continue
                }
                if let existing {
                    applyEntryData(data, to: existing, updatedAt: record.updatedAt)
                    if existing.habit?.id != habit.id {
                        existing.habit?.entries.removeAll { $0.id == existing.id }
                        existing.habit = habit
                        if !habit.entries.contains(where: { $0.id == existing.id }) {
                            habit.entries.append(existing)
                        }
                    }
                } else {
                    let entry = makeEntry(data, updatedAt: record.updatedAt, habit: habit, context: context)
                    entriesById[id] = entry
                }
                removeTombstone(key: "entry:\(id)", maxDate: .distantFuture)
                snapshotEntries[id] = record.updatedAt
            }
        }

        do {
            try context.save()
        } catch {
            throw SyncError.localSaveFailed
        }

        var pushedVersions: [String: Date] = [:]
        for tombstone in pushed {
            if let existing = pushedVersions[tombstone.key] {
                pushedVersions[tombstone.key] = max(existing, tombstone.updatedAt)
            } else {
                pushedVersions[tombstone.key] = tombstone.updatedAt
            }
        }
        let finalTombstones = stateStore.state.tombstones.filter { tombstone in
            if removedTombstoneKeys.contains(tombstone.key) {
                return false
            }
            if let pushedAt = pushedVersions[tombstone.key], tombstone.updatedAt <= pushedAt {
                return false
            }
            return true
        }
        let syncedAt = Date()
        stateStore.commitSyncedState(
            userId: account.userId,
            cursor: response.revision,
            habits: snapshotHabits,
            entries: snapshotEntries,
            lastSyncedAt: syncedAt,
            tombstones: finalTombstones
        )
        publishAfterSync(context: context)
        return SyncRunSummary(
            revision: response.revision,
            applied: response.applied ?? 0,
            conflicts: response.conflicts ?? 0,
            pulled: response.changes.habits.count + response.changes.entries.count,
            lastSyncedAt: syncedAt
        )
    }

    private func performReplace(account: SyncAccount, context: ModelContext) async throws -> SyncRunSummary {
        guard let baseURL = account.baseURL else {
            throw SyncError.invalidServerURL
        }
        let body = SyncRequest(
            since: 0,
            deviceId: SyncDeviceIdentity.deviceId(defaults: defaults),
            changes: SyncChangeSet(habits: [], entries: [])
        )
        let response: SyncResponse = try await send(
            baseURL: baseURL,
            path: "api/sync",
            method: "POST",
            bodyData: try encodeBody(body),
            token: account.sessionToken,
            responseType: SyncResponse.self
        )

        let existingHabits = try context.fetch(FetchDescriptor<Habit>())
        for habit in existingHabits {
            context.delete(habit)
        }
        do {
            try context.save()
        } catch {
            throw SyncError.localSaveFailed
        }
        let leftoverEntries = try context.fetch(FetchDescriptor<HabitEntry>())
        for entry in leftoverEntries {
            context.delete(entry)
        }

        var liveHabits: [String: Habit] = [:]
        var snapshotHabits: [String: Date] = [:]
        for record in response.changes.habits where !record.deleted {
            guard let data = record.data else { continue }
            let id = SyncID.normalize(record.id)
            let habit = makeHabit(data, updatedAt: record.updatedAt, context: context)
            liveHabits[id] = habit
            snapshotHabits[id] = record.updatedAt
        }

        var snapshotEntries: [String: Date] = [:]
        for record in response.changes.entries where !record.deleted {
            guard let data = record.data else { continue }
            let habitId = SyncID.normalize(data.habitId)
            guard let habit = liveHabits[habitId] else { continue }
            let id = SyncID.normalize(record.id)
            _ = makeEntry(data, updatedAt: record.updatedAt, habit: habit, context: context)
            snapshotEntries[id] = record.updatedAt
        }

        do {
            try context.save()
        } catch {
            throw SyncError.localSaveFailed
        }
        let syncedAt = Date()
        stateStore.commitSyncedState(
            userId: account.userId,
            cursor: response.revision,
            habits: snapshotHabits,
            entries: snapshotEntries,
            lastSyncedAt: syncedAt,
            tombstones: []
        )
        publishAfterSync(context: context)
        return SyncRunSummary(
            revision: response.revision,
            applied: response.applied ?? 0,
            conflicts: response.conflicts ?? 0,
            pulled: response.changes.habits.count + response.changes.entries.count,
            lastSyncedAt: syncedAt
        )
    }

    private func applyHabitData(_ data: SyncHabitData, to habit: Habit, updatedAt: Date) {
        habit.name = data.name
        habit.icon = data.icon
        habit.colorHex = data.colorHex
        habit.createdAt = data.createdAt
        habit.frequency = HabitFrequency(rawValue: data.frequency) ?? .daily
        habit.targetPerWeek = data.targetPerWeek
        habit.dailyTarget = data.dailyTarget
        habit.sortOrder = data.sortOrder
        habit.reminderEnabled = data.reminderEnabled
        habit.reminderType = ReminderType(rawValue: data.reminderType) ?? .single
        habit.reminderTime = data.reminderTime
        habit.reminderTimes = data.reminderTimes
        habit.periodicStartTime = data.periodicStartTime
        habit.periodicEndTime = data.periodicEndTime
        habit.periodicIntervalHours = data.periodicIntervalHours
        habit.updatedAt = updatedAt
    }

    private func makeHabit(_ data: SyncHabitData, updatedAt: Date, context: ModelContext) -> Habit {
        let habit = Habit(
            name: data.name,
            icon: data.icon,
            colorHex: data.colorHex,
            reminderTime: data.reminderTime,
            reminderTimes: data.reminderTimes,
            reminderEnabled: data.reminderEnabled,
            frequency: HabitFrequency(rawValue: data.frequency) ?? .daily,
            targetPerWeek: data.targetPerWeek,
            dailyTarget: data.dailyTarget,
            sortOrder: data.sortOrder,
            reminderType: ReminderType(rawValue: data.reminderType) ?? .single,
            periodicStartTime: data.periodicStartTime,
            periodicEndTime: data.periodicEndTime,
            periodicIntervalHours: data.periodicIntervalHours
        )
        habit.id = UUID(uuidString: data.id) ?? UUID()
        habit.createdAt = data.createdAt
        habit.updatedAt = updatedAt
        context.insert(habit)
        return habit
    }

    private func applyEntryData(_ data: SyncEntryData, to entry: HabitEntry, updatedAt: Date) {
        entry.date = data.date
        entry.completed = data.completed
        entry.count = data.count
        entry.updatedAt = updatedAt
    }

    private func makeEntry(_ data: SyncEntryData, updatedAt: Date, habit: Habit, context: ModelContext) -> HabitEntry {
        let entry = HabitEntry(date: data.date, completed: data.completed, count: data.count)
        entry.id = UUID(uuidString: data.id) ?? UUID()
        entry.updatedAt = updatedAt
        entry.habit = habit
        habit.entries.append(entry)
        context.insert(entry)
        return entry
    }

    private func detachEntry(_ entry: HabitEntry) {
        entry.habit?.entries.removeAll { $0.id == entry.id }
        entry.habit = nil
    }

    private func publishAfterSync(context: ModelContext) {
        let habits = (try? context.fetch(FetchDescriptor<Habit>())) ?? []
        WidgetSnapshotPublisher.publish(context: context)
        NotificationService.shared.scheduleSmartReminders(for: habits)
    }
}

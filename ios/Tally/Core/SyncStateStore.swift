//
//  SyncStateStore.swift
//  Tally
//

import Foundation
import Security

@MainActor
protocol SyncAccountStoring {
    func load() throws -> SyncAccount?
    func save(_ account: SyncAccount) throws
    func delete() throws
}

enum SyncAccountStoreError: LocalizedError {
    case keychain(OSStatus)
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .keychain:
            return "Could not access the secure sync account storage."
        case .encodingFailed:
            return "Could not encode the sync account."
        }
    }
}

@MainActor
struct KeychainSyncAccountStore: SyncAccountStoring {
    private let service = "dev.giraycoskun.Tally.sync"
    private let accountKey = "account"

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey
        ]
    }

    func load() throws -> SyncAccount? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess, let data = result as? Data else {
            throw SyncAccountStoreError.keychain(status)
        }
        return try JSONDecoder().decode(SyncAccount.self, from: data)
    }

    func save(_ account: SyncAccount) throws {
        let data = try JSONEncoder().encode(account)
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(baseQuery as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var query = baseQuery
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(query as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw SyncAccountStoreError.keychain(addStatus)
            }
            return
        }
        guard status == errSecSuccess else {
            throw SyncAccountStoreError.keychain(status)
        }
    }

    func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SyncAccountStoreError.keychain(status)
        }
    }
}

@MainActor
enum SyncDeviceIdentity {
    static let deviceIdDefaultsKey = "syncDeviceId"

    static func deviceId(defaults: UserDefaults = .standard) -> String {
        if let stored = defaults.string(forKey: deviceIdDefaultsKey), UUID(uuidString: stored) != nil {
            return stored.lowercased()
        }
        let generated = UUID().uuidString.lowercased()
        defaults.set(generated, forKey: deviceIdDefaultsKey)
        return generated
    }

    static let deviceName = "Tally for iOS"
}

@MainActor
final class SyncStateStore {
    static let shared = SyncStateStore()

    let fileURL: URL
    private(set) var state: SyncState

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = base.appendingPathComponent("Tally", isDirectory: true).appendingPathComponent("sync-state.json")
        }
        self.state = SyncState()
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            state = SyncState()
            return
        }
        state = (try? SyncJSON.decoder().decode(SyncState.self, from: data)) ?? SyncState()
    }

    func save() {
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? SyncJSON.encoder().encode(state) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    func replaceState(_ newState: SyncState) {
        state = newState
        save()
    }

    func recordTombstone(entity: String, id: UUID, at date: Date = SyncTimestamp.now()) {
        upsertTombstone(entity: entity, id: SyncID.normalize(id), at: date)
        save()
    }

    func recordHabitDeletion(_ habit: Habit, at date: Date = SyncTimestamp.now()) {
        recordHabitDeletions([habit], at: date)
    }

    func recordHabitDeletions(_ habits: [Habit], at date: Date = SyncTimestamp.now()) {
        for habit in habits {
            upsertTombstone(entity: "habit", id: SyncID.normalize(habit.id), at: date)
            for entry in habit.entries {
                upsertTombstone(entity: "entry", id: SyncID.normalize(entry.id), at: date)
            }
        }
        save()
    }

    func clearTombstones(habitIds: [UUID], entryIds: [UUID]) {
        let keys = Set(habitIds.map { "habit:\(SyncID.normalize($0))" } + entryIds.map { "entry:\(SyncID.normalize($0))" })
        guard !keys.isEmpty else { return }
        let before = state.tombstones.count
        state.tombstones.removeAll { keys.contains($0.key) }
        if state.tombstones.count != before {
            save()
        }
    }

    func commitSyncedState(
        userId: String,
        cursor: Int,
        habits: [String: Date],
        entries: [String: Date],
        lastSyncedAt: Date,
        tombstones: [SyncTombstone]
    ) {
        state = SyncState(
            version: 1,
            userId: userId,
            cursor: cursor,
            habits: habits,
            entries: entries,
            tombstones: tombstones,
            lastSyncedAt: lastSyncedAt
        )
        save()
    }

    func upsertTombstone(entity: String, id: String, at date: Date) {
        let normalized = SyncID.normalize(id)
        let timestamp = SyncTimestamp.truncated(date)
        let key = "\(entity):\(normalized)"
        if let index = state.tombstones.firstIndex(where: { $0.key == key }) {
            if timestamp > state.tombstones[index].updatedAt {
                state.tombstones[index] = SyncTombstone(entity: entity, id: normalized, updatedAt: timestamp)
            }
        } else {
            state.tombstones.append(SyncTombstone(entity: entity, id: normalized, updatedAt: timestamp))
        }
    }
}

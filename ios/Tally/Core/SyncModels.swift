//
//  SyncModels.swift
//  Tally
//

import Foundation

struct SyncAccount: Codable, Equatable {
    let userId: String
    let username: String
    let sessionId: String
    let sessionToken: String
    let expiresAt: String
    let serverURL: String
    let connectedAt: Date

    var baseURL: URL? {
        SyncServerURL.normalized(serverURL)
    }
}

struct SyncHabitData: Codable, Equatable {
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
}

struct SyncEntryData: Codable, Equatable {
    let id: String
    let habitId: String
    let date: Date
    let completed: Bool
    let count: Int
}

struct SyncRecord<Data: Codable & Equatable>: Codable, Equatable {
    let id: String
    let updatedAt: Date
    let deleted: Bool
    let data: Data?
}

typealias SyncHabitRecord = SyncRecord<SyncHabitData>
typealias SyncEntryRecord = SyncRecord<SyncEntryData>

struct SyncChangeSet: Codable, Equatable {
    let habits: [SyncHabitRecord]
    let entries: [SyncEntryRecord]
}

struct SyncRequest: Codable {
    let since: Int
    let deviceId: String
    let changes: SyncChangeSet
}

struct SyncResponse: Codable {
    let revision: Int
    let serverTime: String?
    let applied: Int?
    let conflicts: Int?
    let changes: SyncChangeSet
}

struct SyncAuthRequest: Codable {
    let username: String
    let deviceId: String
    let deviceName: String?
}

struct SyncLoginRequest: Codable {
    let username: String
    let syncCode: String
    let deviceId: String
    let deviceName: String?
}

struct SyncAuthResponse: Codable {
    let user: User
    let session: Session
    let syncCode: String?

    struct User: Codable {
        let id: String
        let username: String
    }

    struct Session: Codable {
        let id: String
        let token: String
        let expiresAt: String
    }
}

struct SyncLogoutResponse: Codable {
    let ok: Bool
}

struct SyncErrorPayload: Codable {
    let error: String?
}

struct SyncTombstone: Codable, Equatable {
    let entity: String
    let id: String
    let updatedAt: Date

    var key: String {
        "\(entity):\(id)"
    }
}

struct SyncState: Codable {
    var version: Int = 1
    var userId: String?
    var cursor: Int = 0
    var habits: [String: Date] = [:]
    var entries: [String: Date] = [:]
    var tombstones: [SyncTombstone] = []
    var lastSyncedAt: Date?
}

enum SyncTimestamp {
    static func truncated(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded(.down) / 1000)
    }

    static func now() -> Date {
        truncated(Date())
    }
}

enum SyncJSON {
    static func formatISO(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func parseISO(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) {
            return date
        }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(formatISO(date))
        }
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            guard let date = parseISO(value) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Invalid ISO-8601 date: \(value)"
                )
            }
            return date
        }
        return decoder
    }
}

enum SyncServerURL {
    static func normalized(_ rawValue: String) -> URL? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return nil
        }
        components.scheme = scheme
        components.path = components.path.replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
        return components.url
    }

    static func endpoint(_ baseURL: URL, path: String) -> URL {
        var url = baseURL
        for component in path.split(separator: "/") {
            url.appendPathComponent(String(component))
        }
        return url
    }
}

enum SyncID {
    static func normalize(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let uuidPattern = "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
        return trimmed.range(of: uuidPattern, options: .regularExpression) != nil ? trimmed.lowercased() : trimmed
    }

    static func normalize(_ id: UUID) -> String {
        id.uuidString.lowercased()
    }
}

//
//  NotificationInbox.swift
//  Tally
//

import Foundation
import Combine

struct NotificationRecord: Codable, Identifiable, Equatable {
    let id: UUID
    let notificationIdentifier: String
    let habitId: UUID?
    let title: String
    let body: String
    let deliveredAt: Date
    var readAt: Date?

    var isRead: Bool {
        readAt != nil
    }
}

final class NotificationInbox: ObservableObject {
    static let shared = NotificationInbox()
    static let storageKey = "notificationHistory_v1"
    static let maxRecords = 100

    @Published private(set) var records: [NotificationRecord] = []

    private let defaults: UserDefaults
    private let storageKey: String

    init(defaults: UserDefaults = .standard, storageKey: String = NotificationInbox.storageKey) {
        self.defaults = defaults
        self.storageKey = storageKey
        load()
    }

    var unreadCount: Int {
        records.lazy.filter { !$0.isRead }.count
    }

    @discardableResult
    func record(
        identifier: String,
        habitId: UUID?,
        title: String,
        body: String,
        deliveredAt: Date,
        markRead: Bool = false,
        readAt: Date = Date()
    ) -> NotificationRecord {
        if let index = records.firstIndex(where: { record in
            record.notificationIdentifier == identifier &&
                abs(record.deliveredAt.timeIntervalSince(deliveredAt)) < 60
        }) {
            if markRead, records[index].readAt == nil {
                records[index].readAt = readAt
                persist()
            }
            return records[index]
        }

        let record = NotificationRecord(
            id: UUID(),
            notificationIdentifier: identifier,
            habitId: habitId,
            title: title,
            body: body,
            deliveredAt: deliveredAt,
            readAt: markRead ? readAt : nil
        )
        records.append(record)
        records.sort { $0.deliveredAt > $1.deliveredAt }
        if records.count > Self.maxRecords {
            records.removeLast(records.count - Self.maxRecords)
        }
        persist()
        return record
    }

    func markRead(id: UUID, at date: Date = Date()) {
        guard let index = records.firstIndex(where: { $0.id == id }),
              records[index].readAt == nil else {
            return
        }
        records[index].readAt = date
        persist()
    }

    func markAllRead(at date: Date = Date()) {
        var changed = false
        for index in records.indices where records[index].readAt == nil {
            records[index].readAt = date
            changed = true
        }
        if changed {
            persist()
        }
    }

    func merge(_ incoming: [NotificationRecord]) {
        guard !incoming.isEmpty else { return }
        var merged = records
        for record in incoming {
            if let index = merged.firstIndex(where: { existing in
                existing.id == record.id ||
                    (existing.notificationIdentifier == record.notificationIdentifier &&
                        abs(existing.deliveredAt.timeIntervalSince(record.deliveredAt)) < 60)
            }) {
                if merged[index].readAt == nil, let readAt = record.readAt {
                    merged[index].readAt = readAt
                }
            } else {
                merged.append(record)
            }
        }
        merged.sort { $0.deliveredAt > $1.deliveredAt }
        if merged.count > Self.maxRecords {
            merged.removeLast(merged.count - Self.maxRecords)
        }
        guard merged != records else { return }
        records = merged
        persist()
    }

    func removeAll() {
        guard !records.isEmpty else { return }
        records.removeAll()
        defaults.removeObject(forKey: storageKey)
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([NotificationRecord].self, from: data) else {
            return
        }
        records = Array(decoded.sorted { $0.deliveredAt > $1.deliveredAt }.prefix(Self.maxRecords))
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: storageKey)
    }
}

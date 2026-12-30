import Foundation
import Observation

/// What Offload deleted and iOS still keeps in Recently Deleted. Apps can't look into that album, so this
/// counts only Offload's own deletions, for the 30 days iOS keeps them, until the user says it's empty.
nonisolated struct RecentlyDeletedLog: Codable, Equatable, Sendable {
    static let keptDays = 30

    struct Entry: Codable, Equatable, Sendable {
        let date: Date
        let bytes: Int64
        let count: Int
    }

    private(set) var entries: [Entry] = []

    mutating func add(bytes: Int64, count: Int, at date: Date = .now) {
        guard bytes > 0 else { return }
        entries = waiting(at: date) + [Entry(date: date, bytes: bytes, count: count)]
    }

    mutating func clear() { entries = [] }

    func waiting(at date: Date = .now) -> [Entry] {
        entries.filter { date.timeIntervalSince($0.date) < Double(Self.keptDays) * 86_400 }
    }

    func waitingBytes(at date: Date = .now) -> Int64 { waiting(at: date).reduce(0) { $0 + $1.bytes } }
}

@Observable
final class RecentlyDeletedTracker {
    private static let key = "recentlyDeleted.log"
    private(set) var log = RecentlyDeletedLog()
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = SharedContainer.defaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode(RecentlyDeletedLog.self, from: data) {
            log = saved
        }
    }

    var waitingBytes: Int64 { log.waitingBytes() }

    func recordDeletion(bytes: Int64, count: Int) {
        log.add(bytes: bytes, count: count)
        save()
    }

    func markEmptied() {
        log.clear()
        save()
    }

    private func save() { defaults.set(try? JSONEncoder().encode(log), forKey: Self.key) }
}

import Foundation

/// What Shrink still has to finish, kept across launches, so nothing is lost when a batch doesn't end
/// normally (iOS ends the background time, the user stops it, the app is closed, or deletion isn't confirmed):
/// - every copy saved, with its original, so the original is offered for deletion while it's in Photos;
/// - every video queued that didn't get shrunk, so the batch can be resumed;
/// - every video skipped on purpose (already efficient, slow-motion and so on), so the Storage tab can say why
///   its original is still there.
nonisolated struct ShrinkRecord: Codable, Equatable, Sendable {
    struct SavedCopy: Codable, Equatable, Sendable {
        let originalID: String
        let preset: ShrinkPreset
    }

    struct Unfinished: Codable, Equatable, Sendable {
        let id: String
        let preset: ShrinkPreset
        let deleteOriginals: Bool
        /// Why it wasn't shrunk; nil while it's still queued (or the app was closed before it ran).
        var reason: String?
    }

    /// Copy ID → its original.
    private(set) var copies: [String: SavedCopy] = [:]
    /// Videos queued and not shrunk, in queue order.
    private(set) var unfinished: [Unfinished] = []
    /// Videos Shrink looked at and left as they are, with why, in queue order.
    private(set) var skipped: [Skipped] = []

    struct Skipped: Codable, Equatable, Sendable {
        let id: String
        let reason: String
    }

    init() {}

    init(from decoder: Decoder) throws {
        // Fields added later are optional, so a record saved by an earlier version still loads.
        let container = try decoder.container(keyedBy: CodingKeys.self)
        copies = try container.decodeIfPresent([String: SavedCopy].self, forKey: .copies) ?? [:]
        unfinished = try container.decodeIfPresent([Unfinished].self, forKey: .unfinished) ?? []
        skipped = try container.decodeIfPresent([Skipped].self, forKey: .skipped) ?? []
    }

    /// Copy ID → preset, for copies whose label hasn't been read yet.
    var copyPresets: [String: ShrinkPreset] { copies.mapValues(\.preset) }
    /// Copy ID → original ID.
    var originals: [String: String] { copies.mapValues(\.originalID) }

    mutating func queue(_ ids: [String], preset: ShrinkPreset, deleteOriginals: Bool) {
        let known = Set(unfinished.map(\.id))
        for id in ids where !known.contains(id) {
            unfinished.append(Unfinished(id: id, preset: preset, deleteOriginals: deleteOriginals))
        }
        // Queued again: whatever stopped it before no longer applies.
        let queued = Set(ids)
        skipped.removeAll { queued.contains($0.id) }
        for index in unfinished.indices where queued.contains(unfinished[index].id) {
            unfinished[index].reason = nil
        }
    }

    mutating func saved(copyID: String, originalID: String, preset: ShrinkPreset) {
        copies[copyID] = SavedCopy(originalID: originalID, preset: preset)
        finished(originalID)
    }

    /// Done with it: shrunk, or skipped on purpose (already small, slow-motion and so on).
    mutating func finished(_ id: String) {
        unfinished.removeAll { $0.id == id }
        skipped.removeAll { $0.id == id }
    }

    /// Left as it is on purpose, and why.
    mutating func skipped(_ id: String, reason: String) {
        unfinished.removeAll { $0.id == id }
        skipped.removeAll { $0.id == id }
        skipped.append(Skipped(id: id, reason: reason))
    }

    /// Not shrunk, and why: it failed, or the batch stopped before it.
    mutating func stopped(_ id: String, reason: String) {
        guard let index = unfinished.firstIndex(where: { $0.id == id }) else { return }
        unfinished[index].reason = reason
    }

    /// The user doesn't want to resume these, or to hear about the skipped ones again.
    mutating func forgetUnfinished() {
        unfinished.removeAll()
        skipped.removeAll()
    }

    /// The originals are gone: their copies need no more attention.
    mutating func originalsDeleted(_ ids: Set<String>) {
        copies = copies.filter { !ids.contains($0.value.originalID) }
    }

    /// Forgets videos no longer in Photos: copies whose original or copy is gone, and unfinished videos.
    mutating func prune(existing: Set<String>) {
        copies = copies.filter { existing.contains($0.key) && existing.contains($0.value.originalID) }
        unfinished.removeAll { !existing.contains($0.id) }
        skipped.removeAll { !existing.contains($0.id) }
    }

    // MARK: Storage

    private static let defaultsKey = "shrink.record"

    static func load(from defaults: UserDefaults) -> ShrinkRecord {
        guard let data = defaults.data(forKey: defaultsKey),
              let record = try? JSONDecoder().decode(ShrinkRecord.self, from: data) else { return ShrinkRecord() }
        return record
    }

    func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.defaultsKey) }
    }
}

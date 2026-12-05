import Foundation

/// Which videos in Photos are shrunk copies, and of what, so shrinking again doesn't re-encode a copy
/// (losing quality each time) or make a second copy of an original that was kept.
///
/// Keyed by PhotoKit local identifiers, which belong to this device, so it's kept in this device's defaults
/// and not synced. Videos shrunk on another device are still caught by the bitrate rule in `ShrinkEstimate`.
nonisolated struct ShrinkHistory: Codable, Equatable, Sendable {
    struct Copy: Codable, Equatable, Sendable {
        let originalID: String
        let preset: ShrinkPreset
        let date: Date
    }

    /// Shrunk copy's local identifier → what it was made from.
    private(set) var copies: [String: Copy] = [:]

    mutating func record(copyID: String, originalID: String, preset: ShrinkPreset, date: Date = .now) {
        copies[copyID] = Copy(originalID: originalID, preset: preset, date: date)
    }

    /// Forgets copies no longer in the library (the user deleted them), so their originals can be shrunk again.
    mutating func prune(keeping libraryIDs: Set<String>) {
        copies = copies.filter { libraryIDs.contains($0.key) }
    }

    /// Why this video shouldn't be shrunk with this preset because of an earlier shrink, if so.
    func repeatReason(for id: String, preset: ShrinkPreset) -> ShrinkRepeat? {
        if let copy = copies[id] {
            // A High Quality copy may still go down to 1080p: the lower resolution hides the second encode.
            if copy.preset == .highQuality && preset == .smaller { return nil }
            return .alreadyShrunk(copy.preset)
        }
        if copies.values.contains(where: { $0.originalID == id }) { return .hasCopy }
        return nil
    }

    func isShrunkCopy(_ id: String) -> Bool { copies[id] != nil }
}

nonisolated enum ShrinkRepeat: Equatable, Sendable {
    /// This video is a shrunk copy.
    case alreadyShrunk(ShrinkPreset)
    /// This is an original that was kept next to its shrunk copy.
    case hasCopy

    var message: String {
        switch self {
        case .alreadyShrunk(.highQuality):
            "Already shrunk with High Quality. Choose Smaller to shrink it further."
        case .alreadyShrunk:
            "Already shrunk. Shrinking it again would lower the quality for little gain."
        case .hasCopy:
            "A smaller copy is already in Photos. Delete this original in Photos to free the space."
        }
    }

    var shortMessage: String {
        switch self {
        case .alreadyShrunk: "Already shrunk, skipped"
        case .hasCopy: "Has a smaller copy, skipped"
        }
    }
}

/// Loads and saves the history in this device's defaults.
nonisolated enum ShrinkHistoryStore {
    static let key = "shrink.history"

    static func load(from defaults: UserDefaults = .standard) -> ShrinkHistory {
        guard let data = defaults.data(forKey: key),
              let history = try? JSONDecoder().decode(ShrinkHistory.self, from: data) else { return ShrinkHistory() }
        return history
    }

    static func save(_ history: ShrinkHistory, to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: key) }
    }
}

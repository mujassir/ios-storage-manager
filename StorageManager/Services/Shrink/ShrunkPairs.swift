import Foundation
import CoreLocation

/// A shrunk copy and the original it was made from, both still in Photos.
nonisolated struct ShrunkPair: Identifiable, Equatable, Sendable {
    let copy: VideoAsset
    let original: VideoAsset
    let preset: ShrinkPreset
    var id: String { original.id }
    /// What deleting the original frees.
    var savedBytes: Int64 { max(0, original.sizeBytes - copy.sizeBytes) }
}

/// Finds originals kept next to their shrunk copies. The label is only on the copy, so the original is
/// recognised by what Shrink carries over: the same creation date, about the same length, the same place,
/// and a bigger file.
nonisolated enum ShrunkPairFinder {
    /// Creation dates are copied exactly; allow a second for rounding.
    static let dateTolerance: TimeInterval = 1
    /// Places are copied exactly; allow a little for rounding.
    static let locationToleranceMeters: CLLocationDistance = 50

    /// - Parameter copyPresets: videos known to be shrunk copies, with their preset (`ShrinkLabels`).
    static func pairs(in videos: [VideoAsset], copyPresets: [String: ShrinkPreset]) -> [ShrunkPair] {
        let copies = videos.filter { copyPresets[$0.id] != nil && $0.creationDate != nil }
        let candidates = videos.filter { copyPresets[$0.id] == nil && $0.creationDate != nil }
        var used = Set<String>()
        var pairs: [ShrunkPair] = []
        // Biggest copies first, so each original goes to its most likely copy.
        for copy in copies.sorted(by: { $0.sizeBytes > $1.sizeBytes }) {
            guard let preset = copyPresets[copy.id] else { continue }
            let match = candidates
                .filter { !used.contains($0.id) && isOriginal($0, of: copy) }
                .min { abs($0.durationSeconds - copy.durationSeconds) < abs($1.durationSeconds - copy.durationSeconds) }
            guard let match else { continue }
            used.insert(match.id)
            pairs.append(ShrunkPair(copy: copy, original: match, preset: preset))
        }
        return pairs.sorted { $0.savedBytes > $1.savedBytes }
    }

    static func isOriginal(_ original: VideoAsset, of copy: VideoAsset) -> Bool {
        guard original.id != copy.id,
              let originalDate = original.creationDate, let copyDate = copy.creationDate,
              abs(originalDate.timeIntervalSince(copyDate)) <= dateTolerance,
              ShrinkVerification.durationsMatch(original: original.durationSeconds, copy: copy.durationSeconds),
              original.sizeBytes > copy.sizeBytes else { return false }
        switch (original.location, copy.location) {
        case (nil, nil): return true
        case let (a?, b?): return a.distance(from: b) <= locationToleranceMeters
        default: return false
        }
    }
}

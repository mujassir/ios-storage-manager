import Foundation
import CoreLocation

/// An original still in Photos with the shrunk copies made from it: usually one, but there can be more,
/// for example a High Quality and a Smaller copy of the same video.
nonisolated struct ShrunkPair: Identifiable, Equatable, Sendable {
    struct Copy: Identifiable, Equatable, Sendable {
        let video: VideoAsset
        let preset: ShrinkPreset
        var id: String { video.id }
    }

    let original: VideoAsset
    /// Best quality first (High Quality before Smaller, then bigger before smaller), so the first is the
    /// copy kept by default.
    let copies: [Copy]
    var id: String { original.id }

    /// The copy kept unless the user picks another.
    var defaultKept: Copy { copies[0] }

    /// The copies deleted along with the original when `keptID` is kept.
    func extraCopies(keeping keptID: String) -> [Copy] {
        copies.filter { $0.id != keptID }
    }

    /// What's deleted to keep only `keptID`: the original and any other copies.
    func idsToDelete(keeping keptID: String) -> [String] {
        [original.id] + extraCopies(keeping: keptID).map(\.id)
    }

    /// What keeping only `keptID` frees.
    func savedBytes(keeping keptID: String) -> Int64 {
        original.sizeBytes + extraCopies(keeping: keptID).reduce(0) { $0 + $1.video.sizeBytes }
    }

    /// What keeping only the default copy frees.
    var savedBytes: Int64 { savedBytes(keeping: defaultKept.id) }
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
        // Each copy goes to its closest original; an original can have several copies.
        var copiesByOriginal: [String: [ShrunkPair.Copy]] = [:]
        for copy in copies {
            guard let preset = copyPresets[copy.id],
                  let match = candidates
                    .filter({ isOriginal($0, of: copy) })
                    .min(by: { abs($0.durationSeconds - copy.durationSeconds) < abs($1.durationSeconds - copy.durationSeconds) })
            else { continue }
            copiesByOriginal[match.id, default: []].append(ShrunkPair.Copy(video: copy, preset: preset))
        }
        let originals = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return copiesByOriginal.compactMap { originalID, copies in
            originals[originalID].map { ShrunkPair(original: $0, copies: copies.sorted(by: betterFirst)) }
        }
        .sorted { $0.savedBytes > $1.savedBytes }
    }

    /// High Quality before Smaller; within a preset, the bigger (more detailed) copy first.
    private static func betterFirst(_ a: ShrunkPair.Copy, _ b: ShrunkPair.Copy) -> Bool {
        if a.preset != b.preset { return a.preset == .highQuality }
        return a.video.sizeBytes != b.video.sizeBytes ? a.video.sizeBytes > b.video.sizeBytes : a.id < b.id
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

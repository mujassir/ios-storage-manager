import Foundation

/// Which videos Overnight Shrink picks, like an auto-move rule but shrinking instead of uploading.
nonisolated struct AutoShrinkRule: Codable, Sendable, Equatable {
    var isEnabled = false
    /// 0 means any size.
    var minimumSizeMB = 500
    /// 0 means any age.
    var olderThanDays = 30
    var skipFavorites = true
    var preset: ShrinkPreset = .highQuality

    /// The video's kind, place and age fit the rule. Videos only in iCloud are left alone: downloading
    /// gigabytes overnight isn't worth it, and they take almost no space on the iPhone anyway.
    func matches(_ video: VideoAsset, now: Date = .now) -> Bool {
        guard isEnabled, video.isLocallyAvailable else { return false }
        if ShrinkEligibility.reason(for: video) != nil { return false }
        if skipFavorites && video.isFavorite { return false }
        if minimumSizeMB > 0 && video.sizeBytes < Int64(minimumSizeMB) * 1024 * 1024 { return false }
        if olderThanDays > 0 {
            guard let created = video.creationDate,
                  let cutoff = Calendar.current.date(byAdding: .day, value: -olderThanDays, to: now),
                  created < cutoff else { return false }
        }
        return true
    }

    /// Videos to shrink tonight, largest saving first.
    /// - Parameters:
    ///   - copyPresets: videos known to be shrunk copies, with the preset that made them.
    ///   - excluding: originals already shrunk and waiting for the user to free them.
    /// Originals that already have a shrunk copy in Photos are skipped too, so keeping both doesn't make
    /// another copy every night.
    func plan(_ videos: [VideoAsset], copyPresets: [String: ShrinkPreset], excluding waiting: Set<String>,
              now: Date = .now) -> [VideoAsset] {
        let haveCopies = Set(ShrunkPairFinder.pairs(in: videos, copyPresets: copyPresets).map(\.original.id))
        let candidates = videos.filter { video in
            !waiting.contains(video.id) && !haveCopies.contains(video.id) && matches(video, now: now)
                && ShrinkMarker.repeatReason(copyPreset: copyPresets[video.id], requested: preset) == nil
        }
        let plan = ShrinkPlan(videos: candidates, preset: preset, copyPresets: copyPresets)
        return candidates
            .filter { plan.isIncluded($0.id) }
            .sorted { (plan.estimates[$0.id]?.savedBytes ?? 0) > (plan.estimates[$1.id]?.savedBytes ?? 0) }
    }

    var summary: String {
        var parts = [String(localized: "Videos")]
        if minimumSizeMB > 0 {
            parts.append(minimumSizeMB >= 1024 ? String(localized: "over \(minimumSizeMB / 1024) GB") : String(localized: "over \(minimumSizeMB) MB"))
        }
        if olderThanDays > 0 { parts.append(String(localized: "older than \(olderThanDays) days")) }
        if skipFavorites { parts.append(String(localized: "except favorites")) }
        return String(localized: "\(parts.joined(separator: " ")), with \(preset.title)")
    }
}

/// A copy saved overnight whose original is still on the iPhone, waiting for the user to confirm the delete.
nonisolated struct OvernightShrink: Codable, Sendable, Equatable, Identifiable {
    let originalID: String
    let copyID: String
    /// Bytes deleting the original frees.
    let savedBytes: Int64
    let date: Date
    var id: String { originalID }
}

/// When to tell the user about a night's work: right away during the day, at 8:00 if it finished before then.
nonisolated enum OvernightNotificationTime {
    static let morningHour = 8

    /// nil means now.
    static func deliveryComponents(finishedAt date: Date, calendar: Calendar = .current) -> DateComponents? {
        let hour = calendar.component(.hour, from: date)
        guard hour < morningHour else { return nil }
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        components.hour = morningHour
        components.minute = 0
        return components
    }
}

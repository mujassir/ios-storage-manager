import Foundation
import Observation

/// Which videos to suggest shrinking: the Storage tab card, `offload://shrink` and the Shortcuts actions
/// all pick them the same way.
nonisolated struct ShrinkCriteria: Equatable, Sendable {
    var preset: ShrinkPreset = .highQuality
    /// 0 means any size.
    var minimumSizeMB = 0
    /// 0 means any age.
    var olderThanDays = 0
    /// 0 means no limit.
    var maximumCount = 0

    /// The Storage tab card's defaults.
    static let card = ShrinkCriteria()

    /// `offload://shrink?preset=smaller&minMB=500&olderThan=30&max=20` (all optional).
    init(preset: ShrinkPreset = .highQuality, minimumSizeMB: Int = 0, olderThanDays: Int = 0, maximumCount: Int = 0) {
        self.preset = preset
        self.minimumSizeMB = minimumSizeMB
        self.olderThanDays = olderThanDays
        self.maximumCount = maximumCount
    }

    init(queryItems: [URLQueryItem]) {
        func int(_ name: String) -> Int { queryItems.first { $0.name == name }?.value.flatMap(Int.init).map { max(0, $0) } ?? 0 }
        preset = queryItems.first { $0.name == "preset" }?.value.flatMap(ShrinkPreset.init(rawValue:)) ?? .highQuality
        minimumSizeMB = int("minMB")
        olderThanDays = int("olderThan")
        maximumCount = int("max")
    }

    var url: URL {
        var components = URLComponents()
        components.scheme = AppConfig.urlScheme
        components.host = "shrink"
        var items = [URLQueryItem(name: "preset", value: preset.rawValue)]
        if minimumSizeMB > 0 { items.append(URLQueryItem(name: "minMB", value: String(minimumSizeMB))) }
        if olderThanDays > 0 { items.append(URLQueryItem(name: "olderThan", value: String(olderThanDays))) }
        if maximumCount > 0 { items.append(URLQueryItem(name: "max", value: String(maximumCount))) }
        components.queryItems = items
        return components.url!
    }
}

nonisolated struct ShrinkSuggestion: Equatable, Sendable {
    /// The card shows only when shrinking would save at least this much.
    static let cardThresholdBytes: Int64 = 1024 * 1024 * 1024

    /// Largest saving first.
    let videos: [VideoAsset]
    let originalBytes: Int64
    let savedBytes: Int64

    var isWorthACard: Bool { savedBytes >= Self.cardThresholdBytes }

    /// Videos on this iPhone worth shrinking, excluding shrunk copies (`copyPresets`), slow-motion,
    /// Cinematic, already efficient videos and any in `excluding` (being shrunk, or waiting to be freed).
    init(videos library: [VideoAsset], criteria: ShrinkCriteria, copyPresets: [String: ShrinkPreset],
         excluding: Set<String> = [], now: Date = .now) {
        let cutoff = criteria.olderThanDays > 0
            ? Calendar.current.date(byAdding: .day, value: -criteria.olderThanDays, to: now) : nil
        let candidates = library.filter { video in
            guard video.isLocallyAvailable, !excluding.contains(video.id) else { return false }
            if criteria.minimumSizeMB > 0 && video.sizeBytes < Int64(criteria.minimumSizeMB) * 1024 * 1024 { return false }
            if let cutoff {
                guard let created = video.creationDate, created < cutoff else { return false }
            }
            return true
        }
        let plan = ShrinkPlan(videos: candidates, preset: criteria.preset, copyPresets: copyPresets)
        var chosen = candidates
            .filter { plan.isIncluded($0.id) }
            .sorted { (plan.estimates[$0.id]?.savedBytes ?? 0) > (plan.estimates[$1.id]?.savedBytes ?? 0) }
        if criteria.maximumCount > 0 { chosen = Array(chosen.prefix(criteria.maximumCount)) }
        videos = chosen
        originalBytes = chosen.reduce(0) { $0 + (plan.estimates[$1.id]?.originalBytes ?? 0) }
        savedBytes = chosen.reduce(0) { $0 + (plan.estimates[$1.id]?.savedBytes ?? 0) }
    }

    /// "Shrink 12 large videos, save about 9 GB".
    var title: String {
        String(localized: "Shrink \(videos.count) large videos, save about \(ByteFormatting.string(savedBytes))")
    }
}

/// A request to open the Shrink sheet on the Storage tab with suggested videos selected, from
/// `offload://shrink`, the Clouds tab or a Shortcuts action.
@Observable
final class ShrinkRouter {
    var pending: ShrinkCriteria?
    /// Open the Free Up Space screen (`offload://freeup`, from the low storage warning).
    var showsFreeUp = false

    func open(_ criteria: ShrinkCriteria = .card) {
        pending = criteria
    }
}

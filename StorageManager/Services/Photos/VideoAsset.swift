import Foundation
import Photos

/// A video in the user's Photos library, as plain Sendable values (the scan runs off the main thread).
/// Look up the live `PHAsset` with `PhotoLibraryService.asset(for:)` when needed.
nonisolated struct VideoAsset: Identifiable, Hashable, Sendable {
    let id: String              // PHAsset.localIdentifier
    let filename: String
    let sizeBytes: Int64
    let durationSeconds: Double
    let pixelWidth: Int
    let pixelHeight: Int
    let creationDate: Date?
    let latitude: Double?
    let longitude: Double?
    let isScreenRecording: Bool
    let isFavorite: Bool
    /// False when iCloud Photos "Optimize Storage" keeps only a preview on the phone.
    /// Moving such a video frees almost no space.
    let isLocallyAvailable: Bool
    /// Slow-motion: Photos plays it slowed down from its own edit data, which a re-encoded copy would lose.
    var isHighFrameRate = false
    /// Cinematic mode: the depth and focus track can't be carried over to a re-encoded copy.
    var isCinematic = false
    /// Changes when the video is edited in Photos; cached analysis (duplicates) is redone when it does.
    var modificationDate: Date?
    /// A photo on its way through the transfer engine, which handles both the same way.
    var isPhoto = false

    var location: CLLocation? {
        guard let latitude, let longitude else { return nil }
        return CLLocation(latitude: latitude, longitude: longitude)
    }

    func isOlder(thanYears years: Int, now: Date = .now) -> Bool {
        guard let creationDate, let cutoff = Calendar.current.date(byAdding: .year, value: -years, to: now) else { return false }
        return creationDate < cutoff
    }
}

extension VideoAsset {
    /// A photo to move to a cloud: the file shown in Photos, with no length.
    nonisolated init(photo: PhotoAsset) {
        self.init(id: photo.id, filename: photo.filename, sizeBytes: photo.stillBytes, durationSeconds: 0,
                  pixelWidth: photo.pixelWidth, pixelHeight: photo.pixelHeight, creationDate: photo.creationDate,
                  latitude: photo.latitude, longitude: photo.longitude, isScreenRecording: false,
                  isFavorite: photo.isFavorite, isLocallyAvailable: photo.isLocallyAvailable,
                  modificationDate: photo.modificationDate, isPhoto: true)
    }
}

/// Quick filters on the Videos screen.
/// The order of the Videos list.
nonisolated enum VideoSort: String, CaseIterable, Identifiable, Sendable {
    case largest, smallest, newest, oldest, longest

    var id: String { rawValue }

    var title: String {
        switch self {
        case .largest: String(localized: "Largest First")
        case .smallest: String(localized: "Smallest First")
        case .newest: String(localized: "Newest First")
        case .oldest: String(localized: "Oldest First")
        case .longest: String(localized: "Longest First")
        }
    }

    var systemImage: String {
        switch self {
        case .largest: "arrow.down.circle"
        case .smallest: "arrow.up.circle"
        case .newest: "calendar.badge.clock"
        case .oldest: "calendar"
        case .longest: "timer"
        }
    }

    /// Sorted, with size as the tie-breaker (and videos without a date last when sorting by date).
    func sorted(_ videos: [VideoAsset]) -> [VideoAsset] {
        videos.sorted { a, b in
            switch self {
            case .largest: return a.sizeBytes > b.sizeBytes
            case .smallest: return a.sizeBytes < b.sizeBytes
            case .longest:
                return a.durationSeconds != b.durationSeconds ? a.durationSeconds > b.durationSeconds : a.sizeBytes > b.sizeBytes
            case .newest, .oldest:
                switch (a.creationDate, b.creationDate) {
                case let (x?, y?) where x != y: return self == .newest ? x > y : x < y
                case (nil, _?): return false
                case (_?, nil): return true
                default: return a.sizeBytes > b.sizeBytes
                }
            }
        }
    }
}

/// The two halves of the Videos tab: videos stored on this iPhone, and videos only in iCloud Photos.
nonisolated enum VideoPlace: String, CaseIterable, Identifiable, Sendable {
    case onPhone, inICloud

    var id: String { rawValue }

    var title: String {
        switch self {
        case .onPhone: String(localized: "On iPhone")
        case .inICloud: String(localized: "In iCloud")
        }
    }

    func contains(_ video: VideoAsset) -> Bool {
        switch self {
        case .onPhone: video.isLocallyAvailable
        case .inICloud: !video.isLocallyAvailable
        }
    }
}

nonisolated enum VideoFilter: String, CaseIterable, Identifiable, Sendable {
    case all, large, old, screenRecordings, onPhoneOnly
    /// Only in iCloud Photos, not stored on this iPhone: these can be archived (copied) to another cloud.
    case inICloud
    /// Copies made by Shrink (from the label in their files; see `ShrinkLabels`).
    case shrunk

    static let largeThreshold: Int64 = 500 * 1024 * 1024

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .large: String(localized: "Large")
        case .old: String(localized: "Over 1 Year")
        case .screenRecordings: String(localized: "Screen Recordings")
        case .onPhoneOnly: String(localized: "Frees Space")
        case .inICloud: String(localized: "In iCloud")
        case .shrunk: String(localized: "Shrunk")
        }
    }

    /// Like `matches(_:)`, with the IDs of videos known to be shrunk copies for the Shrunk filter.
    func matches(_ video: VideoAsset, shrunkIDs: Set<String>) -> Bool {
        self == .shrunk ? shrunkIDs.contains(video.id) : matches(video)
    }

    /// Without label information the Shrunk filter matches nothing (widgets, dashboard).
    func matches(_ video: VideoAsset) -> Bool {
        switch self {
        case .all: true
        case .large: video.sizeBytes >= Self.largeThreshold
        case .old: video.isOlder(thanYears: 1)
        case .screenRecordings: video.isScreenRecording
        case .onPhoneOnly: video.isLocallyAvailable
        case .inICloud: !video.isLocallyAvailable
        case .shrunk: false
        }
    }
}

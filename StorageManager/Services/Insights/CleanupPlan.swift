import Foundation

/// "Free up 10 GB": what Offload can free, safest first, and which of it reaches the target.
nonisolated struct CleanupPlan: Equatable, Sendable {
    /// In the order they're suggested: nothing lost first, then things only the user can judge.
    enum Kind: Int, CaseIterable, Identifiable, Sendable {
        /// Deleted already; the album only needs emptying.
        case recentlyDeleted
        /// Originals verified in the cloud.
        case verifiedOriginals
        /// Originals next to a smaller copy.
        case shrunkOriginals
        case duplicateVideos
        case shrinkVideos
        case shrinkPhotos
        case livePhotos
        case similarPhotos
        case oldScreenshots
        case moveVideos

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .recentlyDeleted: String(localized: "Empty Recently Deleted")
            case .verifiedOriginals: String(localized: "Delete originals that are safe in your cloud")
            case .shrunkOriginals: String(localized: "Delete originals with smaller copies")
            case .duplicateVideos: String(localized: "Delete duplicate videos")
            case .shrinkVideos: String(localized: "Shrink large videos")
            case .shrinkPhotos: String(localized: "Shrink large photos")
            case .livePhotos: String(localized: "Turn Live Photos into still photos")
            case .similarPhotos: String(localized: "Review similar photos")
            case .oldScreenshots: String(localized: "Delete old screenshots")
            case .moveVideos: String(localized: "Move older videos to your cloud")
            }
        }

        var systemImage: String {
            switch self {
            case .recentlyDeleted: "trash"
            case .verifiedOriginals: "checkmark.icloud"
            case .shrunkOriginals: "square.on.square"
            case .duplicateVideos: "square.on.square.dashed"
            case .shrinkVideos: "arrow.down.right.and.arrow.up.left"
            case .shrinkPhotos: "photo"
            case .livePhotos: "livephoto.slash"
            case .similarPhotos: "photo.stack"
            case .oldScreenshots: "camera.viewfinder"
            case .moveVideos: "icloud.and.arrow.up"
            }
        }
    }

    struct Step: Identifiable, Equatable, Sendable {
        let kind: Kind
        let bytes: Int64
        var id: Kind { kind }
    }

    let targetBytes: Int64
    /// Enough steps to reach the target.
    let steps: [Step]
    /// What's left over once the target is reached.
    let more: [Step]

    var plannedBytes: Int64 { steps.reduce(0) { $0 + $1.bytes } }
    var reachesTarget: Bool { plannedBytes >= targetBytes }

    /// Steps under this aren't worth a line.
    static let minimumStepBytes: Int64 = 10_000_000

    init(targetBytes: Int64, available: [Kind: Int64]) {
        self.targetBytes = targetBytes
        var chosen: [Step] = [], rest: [Step] = []
        var total: Int64 = 0
        for kind in Kind.allCases {
            guard let bytes = available[kind], bytes >= Self.minimumStepBytes else { continue }
            if total < targetBytes {
                chosen.append(Step(kind: kind, bytes: bytes))
                total += bytes
            } else {
                rest.append(Step(kind: kind, bytes: bytes))
            }
        }
        steps = chosen
        more = rest
    }
}

/// When to warn that the iPhone is almost full: under the user's limit, at most once a week.
nonisolated enum LowSpace {
    static let choicesGB = [2, 5, 10]
    static let repeatAfter: TimeInterval = 7 * 86_400

    static func shouldAlert(freeBytes: Int64, limitGB: Int, lastAlert: Date?, now: Date = .now) -> Bool {
        guard limitGB > 0, freeBytes > 0, freeBytes < Int64(limitGB) * 1_000_000_000 else { return false }
        guard let lastAlert else { return true }
        return now.timeIntervalSince(lastAlert) >= repeatAfter
    }
}

/// What the camera's video settings cost, from the videos recorded lately.
nonisolated struct CameraUsage: Equatable, Sendable {
    /// Apple's figure for 1080p at 30 frames a second, High Efficiency: about 60 MB a minute.
    static let bytesPerSecond1080p = 1_000_000.0
    static let days = 90

    let bytesPerMonth: Int64
    /// The part from videos above 1080p.
    let highResBytesPerMonth: Int64
    /// What those would have taken in 1080p.
    let highResIn1080pPerMonth: Int64

    var savingPerMonth: Int64 { max(0, highResBytesPerMonth - highResIn1080pPerMonth) }
    /// Worth a tip from half a gigabyte a month.
    var isWorthATip: Bool { savingPerMonth >= 500_000_000 }

    init(videos: [VideoAsset], now: Date = .now) {
        let recent = videos.filter { video in
            guard let date = video.creationDate, !video.isScreenRecording else { return false }
            return date <= now && now.timeIntervalSince(date) <= Double(Self.days) * 86_400
        }
        let highRes = recent.filter { min($0.pixelWidth, $0.pixelHeight) > 1080 }
        let months = Double(Self.days) / 30
        func monthly(_ bytes: Double) -> Int64 { Int64(bytes / months) }
        bytesPerMonth = monthly(recent.reduce(0) { $0 + Double($1.sizeBytes) })
        highResBytesPerMonth = monthly(highRes.reduce(0) { $0 + Double($1.sizeBytes) })
        highResIn1080pPerMonth = monthly(highRes.reduce(0) { $0 + min(Double($1.sizeBytes), $1.durationSeconds * Self.bytesPerSecond1080p) })
    }
}

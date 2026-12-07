import Foundation

/// Totals for a selection of videos.
nonisolated struct ShrinkPlan: Sendable {
    let estimates: [String: ShrinkEstimate]
    /// IDs of videos that won't be shrunk, in the order given.
    let skippedIDs: [String]
    /// Why each skipped video is skipped, for its row.
    let shortReasons: [String: String]

    /// - Parameter copyPresets: for videos whose Shrink label has been read, the preset that made them.
    init(videos: [VideoAsset], preset: ShrinkPreset, copyPresets: [String: ShrinkPreset] = [:]) {
        var estimates: [String: ShrinkEstimate] = [:]
        var skipped: [String] = []
        var reasons: [String: String] = [:]
        for video in videos {
            let estimate = ShrinkEstimate(preset: preset, sizeBytes: video.sizeBytes, durationSeconds: video.durationSeconds,
                                          width: video.pixelWidth, height: video.pixelHeight)
            estimates[video.id] = estimate
            let reason = ShrinkEligibility.shortReason(for: video, preset: preset, copyPreset: copyPresets[video.id],
                                                       estimate: estimate)
            if let reason {
                skipped.append(video.id)
                reasons[video.id] = reason
            }
        }
        self.estimates = estimates
        self.skippedIDs = skipped
        self.shortReasons = reasons
    }

    func isIncluded(_ id: String) -> Bool { estimates[id] != nil && shortReasons[id] == nil }

    var originalBytes: Int64 { estimates.filter { isIncluded($0.key) }.values.reduce(0) { $0 + $1.originalBytes } }
    var estimatedBytes: Int64 { estimates.filter { isIncluded($0.key) }.values.reduce(0) { $0 + $1.estimatedBytes } }
    var savedBytes: Int64 { originalBytes - estimatedBytes }
}

/// Videos Shrink leaves alone, and why.
nonisolated enum ShrinkEligibility {
    /// Reasons that don't depend on the file: the kind of video. (An earlier shrink is found from the file's
    /// label, by the sheet for videos on the iPhone and by the encoder for the rest.)
    static func reason(for video: VideoAsset) -> String? {
        if video.isHighFrameRate { return String(localized: "Slow-motion videos aren't shrunk yet: the copy would lose the slow-motion effect.") }
        if video.isCinematic { return String(localized: "Cinematic videos aren't shrunk: the copy would lose the focus changes.") }
        if video.durationSeconds <= 0 || video.pixelWidth <= 0 || video.pixelHeight <= 0 { return String(localized: "This video can't be read.") }
        return nil
    }

    /// The short version for a list row, including "already small" from the estimate.
    static func shortReason(for video: VideoAsset, preset: ShrinkPreset, copyPreset: ShrinkPreset? = nil,
                            estimate: ShrinkEstimate?) -> String? {
        if video.isHighFrameRate { return String(localized: "Slow-motion, skipped") }
        if video.isCinematic { return String(localized: "Cinematic, skipped") }
        if video.durationSeconds <= 0 || video.pixelWidth <= 0 || video.pixelHeight <= 0 { return String(localized: "Can't be read") }
        if let repeated = ShrinkMarker.repeatReason(copyPreset: copyPreset, requested: preset) { return repeated.shortMessage }
        if let estimate, !estimate.isWorthwhile { return String(localized: "Already small, skipped") }
        return nil
    }
}

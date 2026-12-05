import Foundation

/// How hard "Shrink" compresses a video.
nonisolated enum ShrinkPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    /// HEVC at the same resolution, with a lower bitrate.
    case highQuality
    /// HEVC at up to 1080p.
    case smaller

    var id: String { rawValue }

    var title: String {
        switch self {
        case .highQuality: "High Quality"
        case .smaller: "Smaller"
        }
    }

    var detail: String {
        switch self {
        case .highQuality: "HEVC at the same resolution. Looks the same on a phone or TV."
        case .smaller: "HEVC at up to 1080p. Best for videos you mostly watch on a phone."
        }
    }

    /// The longest side of the output, or nil to keep the resolution.
    var maxLongEdge: Int? {
        switch self {
        case .highQuality: nil
        case .smaller: 1920
        }
    }

    /// Video bits per pixel per frame. Apple's camera records HEVC at about 0.09 (4K at 30 fps, about 23 Mbit/s)
    /// and H.264 at about 0.19; these keep detail at sizes a phone or TV won't show as different.
    var bitsPerPixel: Double {
        switch self {
        case .highQuality: 0.05
        case .smaller: 0.07
        }
    }
}

/// Output dimensions and bitrates for a shrink, and what it should save. Pure values, no AVFoundation,
/// so the same numbers drive the estimate before the user commits and the encoder settings after.
nonisolated struct ShrinkEstimate: Equatable, Sendable {
    /// What a video keeps from the original at most (copied as is, so its size doesn't change much).
    static let assumedAudioBitsPerSecond: Double = 192_000
    /// Frame rate assumed before the real one is known (Photos doesn't report it).
    static let assumedFrameRate: Double = 30
    /// A shrink must save at least this share of the original...
    static let minimumSavingFraction: Double = 0.25
    /// ...and at least this many bytes, or the video is skipped as already efficient.
    static let minimumSavingBytes: Int64 = 20 * 1024 * 1024
    /// A video whose own rate is less than this many times the preset's target is already efficient:
    /// re-encoding it would cost quality for little gain.
    static let minimumSourceToTargetRatio: Double = 1 / 0.7

    let preset: ShrinkPreset
    let originalBytes: Int64
    let outputWidth: Int
    let outputHeight: Int
    let videoBitsPerSecond: Int
    let estimatedBytes: Int64
    /// The original's bitrate is already close to (or below) what the preset would use.
    let isAlreadyEfficient: Bool

    var savedBytes: Int64 { max(0, originalBytes - estimatedBytes) }
    var savedFraction: Double { originalBytes > 0 ? Double(savedBytes) / Double(originalBytes) : 0 }

    /// False when the video is already efficient: shrinking would save too little to be worth the quality.
    var isWorthwhile: Bool {
        !isAlreadyEfficient && savedBytes >= Self.minimumSavingBytes && savedFraction >= Self.minimumSavingFraction
    }

    /// - Parameters:
    ///   - width, height: the video's pixel size as stored (before rotation; the orientation is kept).
    ///   - frameRate: frames per second, when known.
    ///   - sourceVideoBitsPerSecond: the original's video data rate, when known. Otherwise it's taken
    ///     from the file size and duration.
    ///   - isHDR: 10-bit HDR needs a little more data for the same quality.
    init(preset: ShrinkPreset, sizeBytes: Int64, durationSeconds: Double, width: Int, height: Int,
         frameRate: Double? = nil, sourceVideoBitsPerSecond: Double? = nil, isHDR: Bool = false) {
        self.preset = preset
        originalBytes = max(0, sizeBytes)
        let size = Self.outputSize(width: width, height: height, maxLongEdge: preset.maxLongEdge)
        outputWidth = size.width
        outputHeight = size.height

        let fps = frameRate.flatMap { $0 > 0 ? $0 : nil } ?? Self.assumedFrameRate
        // Frames above 30 per second cost less each: they're closer to the one before.
        let effectiveFPS = min(fps, 30) + max(fps - 30, 0) * 0.5
        var target = Double(outputWidth * outputHeight) * effectiveFPS * preset.bitsPerPixel
        if isHDR { target *= 1.15 }

        let duration = max(durationSeconds, 0)
        let sourceBits = sourceVideoBitsPerSecond
            ?? (duration > 0 ? max(Double(originalBytes) * 8 / duration - Self.assumedAudioBitsPerSecond, 0) : 0)
        // Keep a floor so a tiny or broken estimate never asks the encoder for nothing.
        target = max(target, 250_000)
        videoBitsPerSecond = Int(target.rounded())
        isAlreadyEfficient = sourceBits > 0 && sourceBits < target * Self.minimumSourceToTargetRatio

        if isAlreadyEfficient {
            estimatedBytes = originalBytes
        } else {
            let audioBits = duration > 0 ? Self.assumedAudioBitsPerSecond * duration : 0
            // About 1% container overhead.
            let bytes = (Double(videoBitsPerSecond) * duration + audioBits) / 8 * 1.01
            estimatedBytes = min(Int64(bytes.rounded()), originalBytes)
        }
    }

    /// Scales down to fit `maxLongEdge`, never up, keeping the aspect ratio and even dimensions (HEVC needs them).
    static func outputSize(width: Int, height: Int, maxLongEdge: Int?) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else { return (max(width, 0), max(height, 0)) }
        let longEdge = max(width, height)
        guard let maxLongEdge, longEdge > maxLongEdge else { return (even(width), even(height)) }
        let scale = Double(maxLongEdge) / Double(longEdge)
        return (even(Int((Double(width) * scale).rounded())), even(Int((Double(height) * scale).rounded())))
    }

    private static func even(_ value: Int) -> Int { max(2, value - value % 2) }

    /// "4K", "1080p", "720p" or the pixel size, for the sheet.
    static func resolutionLabel(width: Int, height: Int) -> String {
        let short = min(width, height)
        let long = max(width, height)
        switch (long, short) {
        case (3800..., 2100...): return "4K"
        case (1900..., 1060...): return "1080p"
        case (1260..., 700...): return "720p"
        default: return "\(width)×\(height)"
        }
    }
}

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
        if video.isHighFrameRate { return "Slow-motion videos aren't shrunk yet: the copy would lose the slow-motion effect." }
        if video.isCinematic { return "Cinematic videos aren't shrunk: the copy would lose the focus changes." }
        if video.durationSeconds <= 0 || video.pixelWidth <= 0 || video.pixelHeight <= 0 { return "This video can't be read." }
        return nil
    }

    /// The short version for a list row, including "already small" from the estimate.
    static func shortReason(for video: VideoAsset, preset: ShrinkPreset, copyPreset: ShrinkPreset? = nil,
                            estimate: ShrinkEstimate?) -> String? {
        if video.isHighFrameRate { return "Slow-motion, skipped" }
        if video.isCinematic { return "Cinematic, skipped" }
        if video.durationSeconds <= 0 || video.pixelWidth <= 0 || video.pixelHeight <= 0 { return "Can't be read" }
        if let repeated = ShrinkMarker.repeatReason(copyPreset: copyPreset, requested: preset) { return repeated.shortMessage }
        if let estimate, !estimate.isWorthwhile { return "Already small, skipped" }
        return nil
    }
}

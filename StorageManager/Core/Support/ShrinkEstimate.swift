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
        case .highQuality: String(localized: "High Quality")
        case .smaller: String(localized: "Smaller")
        }
    }

    var detail: String {
        switch self {
        case .highQuality: String(localized: "HEVC at the same resolution. Looks the same on a phone or TV.")
        case .smaller: String(localized: "HEVC at up to 1080p, at a lower bitrate. Best for videos you mostly watch on a phone.")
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

    /// The most this preset may use, as a share of High Quality's bitrate for the same video. Smaller keeps
    /// the resolution of a 1080p or smaller video, where its higher bits per pixel would otherwise make it
    /// the bigger file.
    var maxShareOfHighQualityBitrate: Double? {
        switch self {
        case .highQuality: nil
        case .smaller: 0.6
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
    /// The estimate from the preset alone, before the correction learned from past shrinks (`ShrinkCalibration`).
    let uncorrectedBytes: Int64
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
    ///   - calibration: corrections from past shrinks; `ShrinkCalibration.current` when nil.
    init(preset: ShrinkPreset, sizeBytes: Int64, durationSeconds: Double, width: Int, height: Int,
         frameRate: Double? = nil, sourceVideoBitsPerSecond: Double? = nil, isHDR: Bool = false,
         calibration: ShrinkCalibration? = nil) {
        self.preset = preset
        originalBytes = max(0, sizeBytes)
        let size = Self.outputSize(width: width, height: height, maxLongEdge: preset.maxLongEdge)
        outputWidth = size.width
        outputHeight = size.height

        let fps = frameRate.flatMap { $0 > 0 ? $0 : nil } ?? Self.assumedFrameRate
        // Frames above 30 per second cost less each: they're closer to the one before.
        let effectiveFPS = min(fps, 30) + max(fps - 30, 0) * 0.5
        var target = Double(outputWidth * outputHeight) * effectiveFPS * preset.bitsPerPixel
        if let share = preset.maxShareOfHighQualityBitrate {
            let original = Self.outputSize(width: width, height: height, maxLongEdge: ShrinkPreset.highQuality.maxLongEdge)
            let highQuality = Double(original.width * original.height) * effectiveFPS * ShrinkPreset.highQuality.bitsPerPixel
            target = min(target, highQuality * share)
        }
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
            uncorrectedBytes = originalBytes
        } else {
            let audioBits = duration > 0 ? Self.assumedAudioBitsPerSecond * duration : 0
            // About 1% container overhead.
            let bytes = (Double(videoBitsPerSecond) * duration + audioBits) / 8 * 1.01
            let factor = (calibration ?? .current).factor(preset: preset, outputWidth: outputWidth, outputHeight: outputHeight)
            uncorrectedBytes = Int64(bytes.rounded())
            estimatedBytes = min(Int64((bytes * factor).rounded()), originalBytes)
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

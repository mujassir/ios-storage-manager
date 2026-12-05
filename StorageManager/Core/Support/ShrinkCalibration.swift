import Foundation

/// Corrects Shrink's size estimates from real results on this iPhone.
///
/// After each shrink, the ratio of the copy's actual size to the uncorrected estimate is kept per preset and
/// output resolution. The correction is the median of the last few ratios, clamped to 0.5–2×, and only
/// applies once there are at least two. The encoder's target bitrate doesn't change; only the estimate does.
/// When the encoder settings change (`settingsVersion`), the old results no longer apply and are dropped.
nonisolated struct ShrinkCalibration: Codable, Equatable, Sendable {
    static let maximumSamples = 20
    static let minimumSamples = 2
    static let factorRange: ClosedRange<Double> = 0.5...2

    /// Changes whenever a preset's encoder settings do, so results from older settings are thrown away.
    static var settingsVersion: String {
        ShrinkPreset.allCases
            .map { "\($0.rawValue):\($0.bitsPerPixel):\($0.maxLongEdge.map(String.init) ?? "-"):\($0.maxShareOfHighQualityBitrate.map { "\($0)" } ?? "-")" }
            .joined(separator: ",")
    }

    var version = Self.settingsVersion
    /// Key (preset and resolution class) → actual ÷ estimated, newest last.
    var ratios: [String: [Double]] = [:]

    var isEmpty: Bool { ratios.values.allSatisfy(\.isEmpty) }

    static func key(preset: ShrinkPreset, outputWidth: Int, outputHeight: Int) -> String {
        let longEdge = max(outputWidth, outputHeight)
        let resolution = switch longEdge {
        case 3000...: "4k"
        case 1700...: "1080p"
        case 1100...: "720p"
        default: "small"
        }
        return "\(preset.rawValue).\(resolution)"
    }

    /// The multiplier for estimates of this kind of output; 1 until enough results are known.
    func factor(preset: ShrinkPreset, outputWidth: Int, outputHeight: Int) -> Double {
        guard version == Self.settingsVersion,
              let samples = ratios[Self.key(preset: preset, outputWidth: outputWidth, outputHeight: outputHeight)],
              samples.count >= Self.minimumSamples else { return 1 }
        let sorted = samples.sorted()
        let middle = sorted.count / 2
        let median = sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
        return min(max(median, Self.factorRange.lowerBound), Self.factorRange.upperBound)
    }

    /// Adds one result. Ignores nonsense (nothing estimated or written).
    mutating func record(preset: ShrinkPreset, outputWidth: Int, outputHeight: Int,
                         estimatedBytes: Int64, actualBytes: Int64) {
        if version != Self.settingsVersion { self = ShrinkCalibration() }
        guard estimatedBytes > 0, actualBytes > 0 else { return }
        let key = Self.key(preset: preset, outputWidth: outputWidth, outputHeight: outputHeight)
        var samples = ratios[key, default: []]
        samples.append(Double(actualBytes) / Double(estimatedBytes))
        ratios[key] = Array(samples.suffix(Self.maximumSamples))
    }

    // MARK: The one used by estimates

    private static let storage = CalibrationBox()
    private static let defaultsKey = "shrink.calibration"

    /// What `ShrinkEstimate` uses when not given one. Empty (no correction) until `load()` runs.
    static var current: ShrinkCalibration { storage.value }

    /// Reads the saved calibration; called once at launch.
    static func load(from defaults: UserDefaults) {
        guard let data = defaults.data(forKey: defaultsKey),
              let saved = try? JSONDecoder().decode(ShrinkCalibration.self, from: data) else { return }
        storage.value = saved.version == settingsVersion ? saved : ShrinkCalibration()
    }

    /// Records a result in the shared calibration and saves it.
    static func recordResult(_ estimate: ShrinkEstimate, actualBytes: Int64, defaults: UserDefaults) {
        var calibration = storage.value
        calibration.record(preset: estimate.preset, outputWidth: estimate.outputWidth, outputHeight: estimate.outputHeight,
                           estimatedBytes: estimate.uncorrectedBytes, actualBytes: actualBytes)
        storage.value = calibration
        defaults.set(try? JSONEncoder().encode(calibration), forKey: defaultsKey)
    }
}

nonisolated private final class CalibrationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = ShrinkCalibration()

    var value: ShrinkCalibration {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

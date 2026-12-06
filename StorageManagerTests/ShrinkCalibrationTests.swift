import Testing
import Foundation
import CoreMedia
@testable import StorageManager

struct ShrinkCalibrationTests {
    private let mb: Int64 = 1024 * 1024

    private func recorded(_ ratios: [Double], preset: ShrinkPreset = .highQuality, width: Int = 3840, height: Int = 2160) -> ShrinkCalibration {
        var calibration = ShrinkCalibration()
        for ratio in ratios {
            calibration.record(preset: preset, outputWidth: width, outputHeight: height,
                               estimatedBytes: 1_000 * mb, actualBytes: Int64(Double(1_000 * mb) * ratio))
        }
        return calibration
    }

    @Test func noCorrectionUntilTwoResults() {
        #expect(ShrinkCalibration().factor(preset: .highQuality, outputWidth: 3840, outputHeight: 2160) == 1)
        #expect(recorded([1.4]).factor(preset: .highQuality, outputWidth: 3840, outputHeight: 2160) == 1)
    }

    @Test func usesMedianPerPresetAndResolution() {
        let calibration = recorded([1.2, 1.4, 3.0])
        #expect(abs(calibration.factor(preset: .highQuality, outputWidth: 3840, outputHeight: 2160) - 1.4) < 0.001)
        // Other resolutions and presets are learned separately.
        #expect(calibration.factor(preset: .highQuality, outputWidth: 1920, outputHeight: 1080) == 1)
        #expect(calibration.factor(preset: .smaller, outputWidth: 3840, outputHeight: 2160) == 1)
        #expect(abs(recorded([0.8, 0.9]).factor(preset: .highQuality, outputWidth: 2160, outputHeight: 3840) - 0.85) < 0.001)
    }

    @Test func clampsAndKeepsRecentResults() {
        #expect(recorded([5, 5, 5]).factor(preset: .highQuality, outputWidth: 3840, outputHeight: 2160) == 2)
        #expect(recorded([0.1, 0.1]).factor(preset: .highQuality, outputWidth: 3840, outputHeight: 2160) == 0.5)
        let many = recorded(Array(repeating: 2.0, count: 30) + Array(repeating: 1.1, count: ShrinkCalibration.maximumSamples))
        #expect(abs(many.factor(preset: .highQuality, outputWidth: 3840, outputHeight: 2160) - 1.1) < 0.001)
    }

    @Test func resetsWhenEncoderSettingsChange() {
        var calibration = recorded([1.5, 1.5])
        calibration.version = "old settings"
        #expect(calibration.factor(preset: .highQuality, outputWidth: 3840, outputHeight: 2160) == 1)
        calibration.record(preset: .highQuality, outputWidth: 3840, outputHeight: 2160, estimatedBytes: 100, actualBytes: 120)
        #expect(calibration.version == ShrinkCalibration.settingsVersion)
        #expect(calibration.ratios.values.joined().count == 1)
    }

    @Test func estimateAppliesFactorButKeepsBitrate() {
        let plain = ShrinkEstimate(preset: .highQuality, sizeBytes: 2_100 * mb, durationSeconds: 740, width: 3840, height: 2160,
                                   calibration: ShrinkCalibration())
        let corrected = ShrinkEstimate(preset: .highQuality, sizeBytes: 2_100 * mb, durationSeconds: 740, width: 3840, height: 2160,
                                       calibration: recorded([1.2, 1.2]))
        #expect(corrected.videoBitsPerSecond == plain.videoBitsPerSecond)
        #expect(corrected.uncorrectedBytes == plain.estimatedBytes)
        #expect(abs(Double(corrected.estimatedBytes) / Double(plain.estimatedBytes) - 1.2) < 0.001)
    }

    @Test func ignoresNonsense() {
        var calibration = ShrinkCalibration()
        calibration.record(preset: .smaller, outputWidth: 1920, outputHeight: 1080, estimatedBytes: 0, actualBytes: 10)
        calibration.record(preset: .smaller, outputWidth: 1920, outputHeight: 1080, estimatedBytes: 10, actualBytes: 0)
        #expect(calibration.isEmpty)
    }
}

struct ShrinkPreviewSegmentTests {
    @Test func takesTenSecondsFromTheMiddle() {
        let range = ShrinkPreviewSegment.range(durationSeconds: 60)
        #expect(abs(range.start.seconds - 25) < 0.01)
        #expect(abs(range.duration.seconds - 10) < 0.01)
    }

    @Test func takesFiveSecondsWhenSetTo() {
        let range = ShrinkPreviewSegment.range(durationSeconds: 60, length: 5)
        #expect(abs(range.start.seconds - 27.5) < 0.01)
        #expect(abs(range.duration.seconds - 5) < 0.01)
    }

    @Test func shortVideoUsesAllOfIt() {
        let range = ShrinkPreviewSegment.range(durationSeconds: 3)
        #expect(range.start.seconds == 0)
        #expect(abs(range.duration.seconds - 3) < 0.01)
    }
}

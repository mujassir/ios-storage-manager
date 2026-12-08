import Testing
import Foundation
@testable import StorageManager

struct ShrinkEstimateTests {
    private let mb: Int64 = 1024 * 1024
    private let gb: Int64 = 1024 * 1024 * 1024

    private func video(sizeBytes: Int64, seconds: Double, width: Int = 3840, height: Int = 2160,
                       slowMotion: Bool = false, cinematic: Bool = false, id: String = UUID().uuidString) -> VideoAsset {
        VideoAsset(
            id: id, filename: "IMG.MOV", sizeBytes: sizeBytes, durationSeconds: seconds,
            pixelWidth: width, pixelHeight: height, creationDate: nil, latitude: nil, longitude: nil,
            isScreenRecording: false, isFavorite: false, isLocallyAvailable: true,
            isHighFrameRate: slowMotion, isCinematic: cinematic
        )
    }

    /// A 4K 30 fps HEVC video from the camera runs at about 23 Mbit/s: 2.1 GB is about 12 minutes.
    @Test func camera4KSavesALot() {
        let estimate = ShrinkEstimate(preset: .highQuality, sizeBytes: 2_100 * mb, durationSeconds: 740, width: 3840, height: 2160)
        #expect(estimate.outputWidth == 3840 && estimate.outputHeight == 2160)
        #expect(estimate.isWorthwhile)
        #expect(estimate.estimatedBytes < 1_400 * mb)
        #expect(estimate.estimatedBytes > 900 * mb)

        let smaller = ShrinkEstimate(preset: .smaller, sizeBytes: 2_100 * mb, durationSeconds: 740, width: 3840, height: 2160)
        #expect(smaller.outputWidth == 1920 && smaller.outputHeight == 1080)
        #expect(smaller.estimatedBytes < estimate.estimatedBytes)
        #expect(smaller.estimatedBytes < 700 * mb)
    }

    /// At 1080p and below Smaller keeps the resolution; it must still make the smaller file.
    @Test(arguments: [(1920, 1080), (1080, 1920), (1280, 720), (3840, 2160)])
    func smallerIsAlwaysBelowHighQuality(size: (Int, Int)) {
        let calibration = ShrinkCalibration()
        let highQuality = ShrinkEstimate(preset: .highQuality, sizeBytes: 2 * gb, durationSeconds: 600,
                                         width: size.0, height: size.1, calibration: calibration)
        let smaller = ShrinkEstimate(preset: .smaller, sizeBytes: 2 * gb, durationSeconds: 600,
                                     width: size.0, height: size.1, calibration: calibration)
        #expect(smaller.videoBitsPerSecond < highQuality.videoBitsPerSecond)
        #expect(smaller.estimatedBytes < highQuality.estimatedBytes)
    }

    @Test func alreadyEfficientVideoIsSkipped() {
        // 1080p at about 2.3 Mbit/s: below what High Quality would use.
        let estimate = ShrinkEstimate(preset: .highQuality, sizeBytes: 80 * mb, durationSeconds: 300, width: 1920, height: 1080)
        #expect(!estimate.isWorthwhile)
    }

    @Test func smallSavingIsSkipped() {
        // Big share, but under 20 MB in total.
        let estimate = ShrinkEstimate(preset: .smaller, sizeBytes: 20 * mb, durationSeconds: 5, width: 3840, height: 2160)
        #expect(estimate.savedFraction > 0.25)
        #expect(!estimate.isWorthwhile)
    }

    @Test func lowBitrateSourceIsAlreadyEfficient() {
        // A 4K source at 8 Mbit/s: High Quality would use more than that, Smaller still saves.
        let highQuality = ShrinkEstimate(preset: .highQuality, sizeBytes: 1 * gb, durationSeconds: 1000, width: 3840, height: 2160,
                                         sourceVideoBitsPerSecond: 8_000_000)
        #expect(highQuality.isAlreadyEfficient)
        #expect(!highQuality.isWorthwhile)
        #expect(highQuality.savedBytes == 0)
        let smaller = ShrinkEstimate(preset: .smaller, sizeBytes: 1 * gb, durationSeconds: 1000, width: 3840, height: 2160,
                                     sourceVideoBitsPerSecond: 8_000_000)
        #expect(!smaller.isAlreadyEfficient)
        #expect(smaller.isWorthwhile)
    }

    @Test func estimateNeverExceedsOriginal() {
        let estimate = ShrinkEstimate(preset: .highQuality, sizeBytes: 10 * mb, durationSeconds: 600, width: 3840, height: 2160)
        #expect(estimate.estimatedBytes <= estimate.originalBytes)
        #expect(estimate.savedBytes >= 0)
    }

    @Test func higherFrameRateAndHDRCostMore() {
        let base = ShrinkEstimate(preset: .highQuality, sizeBytes: 4 * gb, durationSeconds: 600, width: 3840, height: 2160, frameRate: 30)
        let sixty = ShrinkEstimate(preset: .highQuality, sizeBytes: 4 * gb, durationSeconds: 600, width: 3840, height: 2160, frameRate: 60)
        let hdr = ShrinkEstimate(preset: .highQuality, sizeBytes: 4 * gb, durationSeconds: 600, width: 3840, height: 2160, frameRate: 30, isHDR: true)
        #expect(sixty.videoBitsPerSecond > base.videoBitsPerSecond)
        #expect(sixty.videoBitsPerSecond < base.videoBitsPerSecond * 2)
        #expect(hdr.videoBitsPerSecond > base.videoBitsPerSecond)
    }

    @Test func outputSizeKeepsAspectAndOrientation() {
        let landscape = ShrinkEstimate.outputSize(width: 3840, height: 2160, maxLongEdge: 1920)
        #expect(landscape.width == 1920 && landscape.height == 1080)
        // Stored portrait (rare; most portrait videos are landscape with a rotation).
        let portrait = ShrinkEstimate.outputSize(width: 2160, height: 3840, maxLongEdge: 1920)
        #expect(portrait.width == 1080 && portrait.height == 1920)
        // Never scaled up.
        let small = ShrinkEstimate.outputSize(width: 1280, height: 720, maxLongEdge: 1920)
        #expect(small.width == 1280 && small.height == 720)
        // Even dimensions.
        let odd = ShrinkEstimate.outputSize(width: 1441, height: 1081, maxLongEdge: nil)
        #expect(odd.width % 2 == 0 && odd.height % 2 == 0)
    }

    @Test func resolutionLabels() {
        #expect(ShrinkEstimate.resolutionLabel(width: 3840, height: 2160) == "4K")
        #expect(ShrinkEstimate.resolutionLabel(width: 1080, height: 1920) == "1080p")
        #expect(ShrinkEstimate.resolutionLabel(width: 1280, height: 720) == "720p")
        #expect(ShrinkEstimate.resolutionLabel(width: 640, height: 480) == "640×480")
    }

    @Test func planTotalsOnlyIncludedVideos() {
        let big = video(sizeBytes: 2_100 * mb, seconds: 740, id: "big")
        let efficient = video(sizeBytes: 80 * mb, seconds: 300, width: 1920, height: 1080, id: "efficient")
        let slowMo = video(sizeBytes: 2 * gb, seconds: 120, slowMotion: true, id: "slowmo")
        let cinematic = video(sizeBytes: 2 * gb, seconds: 120, cinematic: true, id: "cinematic")
        let plan = ShrinkPlan(videos: [big, efficient, slowMo, cinematic], preset: .highQuality)
        #expect(plan.isIncluded("big"))
        #expect(plan.skippedIDs == ["efficient", "slowmo", "cinematic"])
        #expect(plan.originalBytes == 2_100 * mb)
        #expect(plan.savedBytes == plan.estimates["big"]!.savedBytes)
    }

    @Test func eligibilityReasons() {
        #expect(ShrinkEligibility.reason(for: video(sizeBytes: gb, seconds: 60)) == nil)
        #expect(ShrinkEligibility.reason(for: video(sizeBytes: gb, seconds: 60, slowMotion: true)) != nil)
        #expect(ShrinkEligibility.reason(for: video(sizeBytes: gb, seconds: 60, cinematic: true)) != nil)
        #expect(ShrinkEligibility.reason(for: video(sizeBytes: gb, seconds: 0)) != nil)
    }

    /// A Smaller copy whose encoder overshot its target by 10% would pass the bitrate rule for High Quality;
    /// its label still skips it.
    @Test func labelledCopyIsSkippedEvenWhenTheEncoderOvershot() {
        let copy = video(sizeBytes: 446 * mb, seconds: 740, width: 1920, height: 1080, id: "copy")
        #expect(ShrinkPlan(videos: [copy], preset: .highQuality).isIncluded("copy"))
        let plan = ShrinkPlan(videos: [copy], preset: .highQuality, copyPresets: ["copy": .smaller])
        #expect(!plan.isIncluded("copy"))
        #expect(plan.shortReasons["copy"] == "Already shrunk, skipped")
        #expect(plan.savedBytes == 0)
    }

    @Test func highQualityCopyMayStillGoToSmaller() {
        let copy = video(sizeBytes: 1_200 * mb, seconds: 740, id: "copy")
        #expect(ShrinkPlan(videos: [copy], preset: .smaller, copyPresets: ["copy": .highQuality]).isIncluded("copy"))
        #expect(!ShrinkPlan(videos: [copy], preset: .highQuality, copyPresets: ["copy": .highQuality]).isIncluded("copy"))
    }
}

struct ShrunkFilterTests {
    private func video(id: String) -> VideoAsset {
        VideoAsset(id: id, filename: "IMG.MOV", sizeBytes: 1, durationSeconds: 1, pixelWidth: 1920, pixelHeight: 1080,
                   creationDate: nil, latitude: nil, longitude: nil, isScreenRecording: false, isFavorite: false,
                   isLocallyAvailable: true)
    }

    @Test func matchesKnownShrunkCopiesOnly() {
        #expect(VideoFilter.shrunk.matches(video(id: "copy"), shrunkIDs: ["copy"]))
        #expect(!VideoFilter.shrunk.matches(video(id: "other"), shrunkIDs: ["copy"]))
        // Without labels (widgets, dashboard) it matches nothing.
        #expect(!VideoFilter.shrunk.matches(video(id: "copy")))
        // Other filters ignore the labels.
        #expect(VideoFilter.all.matches(video(id: "other"), shrunkIDs: []))
        #expect(VideoFilter(rawValue: "shrunk") == .shrunk)
    }
}

struct ShrinkMarkerTests {
    @Test func repeatRules() {
        #expect(ShrinkMarker.repeatReason(copyPreset: nil, requested: .highQuality) == nil)
        #expect(ShrinkMarker.repeatReason(copyPreset: .highQuality, requested: .highQuality) == .alreadyShrunk(.highQuality))
        #expect(ShrinkMarker.repeatReason(copyPreset: .highQuality, requested: .smaller) == nil)
        #expect(ShrinkMarker.repeatReason(copyPreset: .smaller, requested: .smaller) == .alreadyShrunk(.smaller))
        #expect(ShrinkMarker.repeatReason(copyPreset: .smaller, requested: .highQuality) == .alreadyShrunk(.smaller))
    }

    @Test func labelValues() {
        #expect(ShrinkMarker.preset(fromValue: "highQuality") == .highQuality)
        #expect(ShrinkMarker.preset(fromValue: "smaller") == .smaller)
        #expect(ShrinkMarker.preset(fromValue: "something else") == nil)
        #expect(ShrinkMarker.preset(fromValue: nil) == nil)
    }
}

struct ShrinkSafetyTests {
    @Test func durationsMustMatch() {
        #expect(ShrinkVerification.durationsMatch(original: 60, copy: 59.97))
        #expect(ShrinkVerification.durationsMatch(original: 3600, copy: 3570))   // within 1%
        #expect(!ShrinkVerification.durationsMatch(original: 60, copy: 30))
        #expect(!ShrinkVerification.durationsMatch(original: 60, copy: 0))
        #expect(!ShrinkVerification.durationsMatch(original: 60, copy: .nan))
    }

    @Test func pausesWhenHotOrLowOnBattery() {
        #expect(ShrinkPauseReason.reason(thermal: .nominal, batteryLevel: 0.8, isCharging: false, lowPowerMode: false, pauseOnLowPower: true) == nil)
        #expect(ShrinkPauseReason.reason(thermal: .serious, batteryLevel: 0.8, isCharging: true, lowPowerMode: false, pauseOnLowPower: true) == .hot)
        #expect(ShrinkPauseReason.reason(thermal: .fair, batteryLevel: 0.1, isCharging: false, lowPowerMode: false, pauseOnLowPower: true) == .lowBattery)
        #expect(ShrinkPauseReason.reason(thermal: .fair, batteryLevel: 0.1, isCharging: true, lowPowerMode: false, pauseOnLowPower: true) == nil)
        // Simulator reports -1.
        #expect(ShrinkPauseReason.reason(thermal: .nominal, batteryLevel: -1, isCharging: false, lowPowerMode: false, pauseOnLowPower: true) == nil)
        #expect(ShrinkPauseReason.reason(thermal: .nominal, batteryLevel: 0.5, isCharging: false, lowPowerMode: true, pauseOnLowPower: true) == .lowPowerMode)
        #expect(ShrinkPauseReason.reason(thermal: .nominal, batteryLevel: 0.5, isCharging: false, lowPowerMode: true, pauseOnLowPower: false) == nil)
    }
}

struct ShrinkPreviewLayoutTests {
    /// Upright screen: a landscape video stacks, a portrait one sits side by side. Sideways screen: side by side.
    @Test func picksTheBiggerArrangement() {
        let upright = CGSize(width: 370, height: 600), sideways = CGSize(width: 800, height: 220)
        #expect(ShrinkPreviewLayout.stacks(aspectRatio: 16 / 9, in: upright))
        #expect(!ShrinkPreviewLayout.stacks(aspectRatio: 9 / 16, in: upright))
        #expect(!ShrinkPreviewLayout.stacks(aspectRatio: 16 / 9, in: sideways))
        #expect(!ShrinkPreviewLayout.stacks(aspectRatio: 9 / 16, in: sideways))
    }
}

import Foundation
import AVFoundation
import CoreMedia
import VideoToolbox

nonisolated enum ShrinkError: LocalizedError, Equatable {
    case noVideoTrack
    case alreadyEfficient
    case alreadyShrunk(ShrinkRepeat)
    case unsupportedSettings
    case readFailed(String)
    case writeFailed(String)
    case copyNotVerified
    case notSmaller

    var errorDescription: String? {
        switch self {
        case .noVideoTrack: String(localized: "This video has no picture to re-encode.")
        case .alreadyEfficient: String(localized: "Already efficient: a smaller copy would save too little.")
        case .alreadyShrunk(let reason): reason.message
        case .unsupportedSettings: String(localized: "This iPhone can't encode this video in HEVC.")
        case .readFailed(let reason): String(localized: "Couldn't read the video. \(reason)")
        case .writeFailed(let reason): String(localized: "Couldn't write the smaller copy. \(reason)")
        case .copyNotVerified: String(localized: "The smaller copy didn't check out, so the original was kept.")
        case .notSmaller: String(localized: "The new copy wasn't smaller, so the original was kept.")
        }
    }

    /// The video is fine as it is: list it as skipped, not failed.
    var isSkip: Bool {
        switch self {
        case .alreadyEfficient, .alreadyShrunk: true
        default: false
        }
    }
}

/// Re-encodes one video file to a smaller HEVC file: AVAssetReader → AVAssetWriter, so the bitrate can be set
/// (AVAssetExportSession presets can't lower it at the same resolution).
///
/// Kept from the original: orientation, the movie's metadata (date, place, camera), every audio track as is
/// (no re-encoding), HDR as 10-bit HEVC with the same color primaries and transfer function. Dolby Vision
/// metadata isn't carried over: the copy plays as plain HDR (HLG or HDR10).
final class VideoReencoder {
    struct Output {
        let url: URL
        let bytes: Int64
        let durationSeconds: Double
        let estimate: ShrinkEstimate
    }

    /// - Parameters:
    ///   - segment: only this part, for a preview. The copy isn't checked against the original then, and
    ///     a video that isn't worth shrinking is still encoded.
    ///   - shouldPause: polled while encoding; while it returns true the encoder waits (too hot, battery low).
    ///   - progress: 0...1, called on the main actor.
    func reencode(source: URL, to destination: URL, preset: ShrinkPreset, segment: CMTimeRange? = nil,
                  shouldPause: @escaping @Sendable () -> Bool,
                  progress: @escaping @MainActor @Sendable (Double) -> Void) async throws -> Output {
        let asset = AVURLAsset(url: source)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else { throw ShrinkError.noVideoTrack }
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let (naturalSize, transform, frameRate, dataRate, formats, characteristics) = try await videoTrack.load(
            .naturalSize, .preferredTransform, .nominalFrameRate, .estimatedDataRate, .formatDescriptions, .mediaCharacteristics)
        let duration = try await asset.load(.duration)
        let metadata = try await asset.load(.metadata)
        // A copy Shrink made earlier (on any device) carries its label.
        let copyPreset = await Self.shrinkLabel(in: metadata)
        if segment == nil, let repeated = ShrinkMarker.repeatReason(copyPreset: copyPreset, requested: preset) {
            throw ShrinkError.alreadyShrunk(repeated)
        }
        let durationSeconds = duration.seconds.isFinite ? duration.seconds : 0
        let sourceBytes = try FileHasher.fileSize(of: source)

        let isHDR = characteristics.contains(.containsHDRVideo)
        let estimate = ShrinkEstimate(
            preset: preset, sizeBytes: sourceBytes, durationSeconds: durationSeconds,
            width: Int(naturalSize.width.rounded()), height: Int(naturalSize.height.rounded()),
            frameRate: Double(frameRate), sourceVideoBitsPerSecond: dataRate > 0 ? Double(dataRate) : nil, isHDR: isHDR
        )
        guard estimate.isWorthwhile || segment != nil else { throw ShrinkError.alreadyEfficient }

        try? FileManager.default.removeItem(at: destination)
        let reader: AVAssetReader
        let writer: AVAssetWriter
        do {
            reader = try AVAssetReader(asset: asset)
            writer = try AVAssetWriter(outputURL: destination, fileType: .mov)
        } catch {
            throw ShrinkError.readFailed(error.localizedDescription)
        }
        // The original's metadata (date, place, camera), with this shrink's label in place of any earlier one.
        writer.metadata = metadata.filter { $0.identifier != Self.labelIdentifier } + [Self.label(for: preset)]
        writer.shouldOptimizeForNetworkUse = false

        // Video: decode to 4:2:0 (10-bit for HDR), encode HEVC at the planned size and bitrate.
        let pixelFormat = isHDR ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let videoOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: pixelFormat,
        ])
        videoOutput.alwaysCopiesSampleData = false

        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: estimate.videoBitsPerSecond,
            AVVideoProfileLevelKey: (isHDR ? kVTProfileLevel_HEVC_Main10_AutoLevel : kVTProfileLevel_HEVC_Main_AutoLevel) as String,
            AVVideoAllowFrameReorderingKey: true,
        ]
        if frameRate > 0 { compression[AVVideoExpectedSourceFrameRateKey] = Int(frameRate.rounded()) }
        var videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: estimate.outputWidth,
            AVVideoHeightKey: estimate.outputHeight,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoCompressionPropertiesKey: compression,
        ]
        if let color = Self.colorProperties(of: formats.first) { videoSettings[AVVideoColorPropertiesKey] = color }
        guard writer.canApply(outputSettings: videoSettings, forMediaType: .video) else { throw ShrinkError.unsupportedSettings }
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.transform = transform
        videoInput.expectsMediaDataInRealTime = false
        guard reader.canAdd(videoOutput), writer.canAdd(videoInput) else { throw ShrinkError.unsupportedSettings }
        reader.add(videoOutput)
        writer.add(videoInput)

        // Audio: copied as is. A track the writer can't take (rare formats) is left out rather than failing.
        var pumps = [TrackPump(output: videoOutput, input: videoInput, label: "video")]
        for (index, track) in audioTracks.enumerated() {
            let hint = try await track.load(.formatDescriptions).first
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            output.alwaysCopiesSampleData = false
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: hint)
            input.expectsMediaDataInRealTime = false
            guard reader.canAdd(output), writer.canAdd(input) else { continue }
            reader.add(output)
            writer.add(input)
            pumps.append(TrackPump(output: output, input: input, label: "audio\(index)"))
        }

        if let segment { reader.timeRange = segment }
        guard reader.startReading() else { throw ShrinkError.readFailed(reader.error?.localizedDescription ?? "") }
        guard writer.startWriting() else {
            reader.cancelReading()
            throw ShrinkError.writeFailed(writer.error?.localizedDescription ?? "")
        }
        let startTime = segment?.start ?? .zero
        writer.startSession(atSourceTime: startTime)

        let stop = StopFlag()
        let allPumps = pumps
        // Ends every track: after a failed write the other tracks' callbacks may never come again.
        let stopAll: @Sendable () -> Void = {
            stop.set()
            for pump in allPumps { pump.end() }
        }
        let totalSeconds = max(segment.map { $0.duration.seconds } ?? durationSeconds, 0.001)
        let startSeconds = startTime.seconds
        let report: @Sendable (Double) -> Void = { seconds in
            Task { @MainActor in progress(min(max((seconds - startSeconds) / totalSeconds, 0), 1)) }
        }
        await withTaskCancellationHandler {
            await withTaskGroup(of: Void.self) { group in
                for (index, pump) in allPumps.enumerated() {
                    group.addTask {
                        await pump.run(stop: stop, shouldPause: shouldPause,
                                       onSample: index == 0 ? report : nil, onFailure: stopAll)
                    }
                }
            }
        } onCancel: {
            stopAll()
        }

        func discard() {
            if reader.status == .reading { reader.cancelReading() }
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: destination)
        }
        if Task.isCancelled {
            discard()
            throw CancellationError()
        }
        if writer.status == .failed {
            let reason = writer.error?.localizedDescription ?? ""
            discard()
            throw ShrinkError.writeFailed(reason)
        }
        if reader.status == .failed {
            let reason = reader.error?.localizedDescription ?? ""
            discard()
            throw ShrinkError.readFailed(reason)
        }
        await writer.finishWriting()
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: destination)
            throw ShrinkError.writeFailed(writer.error?.localizedDescription ?? "")
        }
        progress(1)

        if segment != nil {
            let bytes = (try? FileHasher.fileSize(of: destination)) ?? 0
            return Output(url: destination, bytes: bytes, durationSeconds: totalSeconds, estimate: estimate)
        }
        let output = try await Self.verify(destination, sourceDuration: durationSeconds, sourceBytes: sourceBytes)
        return Output(url: destination, bytes: output.bytes, durationSeconds: output.duration, estimate: estimate)
    }

    // MARK: Label

    private static let labelIdentifier = AVMetadataItem.identifier(forKey: ShrinkMarker.key, keySpace: .quickTimeMetadata)

    private static func label(for preset: ShrinkPreset) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.keySpace = .quickTimeMetadata
        item.key = ShrinkMarker.key as NSString
        item.value = preset.rawValue as NSString
        item.dataType = kCMMetadataBaseDataType_UTF8 as String
        return item
    }

    /// The preset in a file's Shrink label, if it has one.
    static func shrinkLabel(in metadata: [AVMetadataItem]) async -> ShrinkPreset? {
        guard let labelIdentifier,
              let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: labelIdentifier).first else { return nil }
        return ShrinkMarker.preset(fromValue: try? await item.load(.stringValue))
    }

    /// Opens the new file and checks it has a picture, about the same length, and is smaller.
    private static func verify(_ url: URL, sourceDuration: Double, sourceBytes: Int64) async throws -> (bytes: Int64, duration: Double) {
        let asset = AVURLAsset(url: url)
        let duration = (try? await asset.load(.duration))?.seconds ?? 0
        let hasVideo = !((try? await asset.loadTracks(withMediaType: .video)) ?? []).isEmpty
        let bytes = (try? FileHasher.fileSize(of: url)) ?? 0
        guard ShrinkVerification.durationsMatch(original: sourceDuration, copy: duration), hasVideo, bytes > 0 else {
            throw ShrinkError.copyNotVerified
        }
        guard bytes < sourceBytes else { throw ShrinkError.notSmaller }
        return (bytes, duration)
    }

    /// The source's color primaries, transfer function and matrix, so the copy looks the same (HDR stays HDR).
    private static func colorProperties(of format: CMFormatDescription?) -> [String: Any]? {
        guard let format else { return nil }
        func value(_ key: CFString) -> String? {
            CMFormatDescriptionGetExtension(format, extensionKey: key) as? String
        }
        guard let primaries = value(kCMFormatDescriptionExtension_ColorPrimaries),
              let transfer = value(kCMFormatDescriptionExtension_TransferFunction),
              let matrix = value(kCMFormatDescriptionExtension_YCbCrMatrix) else { return nil }
        return [
            AVVideoColorPrimariesKey: primaries,
            AVVideoTransferFunctionKey: transfer,
            AVVideoYCbCrMatrixKey: matrix,
        ]
    }
}

/// Copies samples from one reader output to one writer input on its own serial queue until the track ends,
/// the writer fails, or the shrink is stopped. Everything after `init` happens on that queue.
nonisolated final class TrackPump: @unchecked Sendable {
    private let output: AVAssetReaderOutput
    private let input: AVAssetWriterInput
    private let queue: DispatchQueue
    private var continuation: CheckedContinuation<Void, Never>?

    init(output: AVAssetReaderOutput, input: AVAssetWriterInput, label: String) {
        self.output = output
        self.input = input
        queue = DispatchQueue(label: "shrink.\(label)", qos: .userInitiated)
    }

    func run(stop: StopFlag, shouldPause: @escaping @Sendable () -> Bool,
             onSample: (@Sendable (Double) -> Void)?, onFailure: @escaping @Sendable () -> Void) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                self.continuation = continuation
                if stop.isSet { return self.finish() }
                self.input.requestMediaDataWhenReady(on: self.queue) {
                    self.pumpWhileReady(stop: stop, shouldPause: shouldPause, onSample: onSample, onFailure: onFailure)
                }
            }
        }
    }

    /// Ends this track now, wherever it is.
    func end() {
        queue.async { self.finish() }
    }

    private func pumpWhileReady(stop: StopFlag, shouldPause: @Sendable () -> Bool,
                                onSample: (@Sendable (Double) -> Void)?, onFailure: @Sendable () -> Void) {
        guard continuation != nil else { return }
        while input.isReadyForMoreMediaData {
            // Waiting here only blocks this track's own queue.
            while shouldPause() && !stop.isSet { Thread.sleep(forTimeInterval: 2) }
            if stop.isSet { return finish() }
            guard let sample = output.copyNextSampleBuffer() else { return finish() }
            guard input.append(sample) else {
                finish()
                return onFailure()
            }
            if let onSample {
                let time = CMSampleBufferGetPresentationTimeStamp(sample)
                if time.isNumeric { onSample(time.seconds) }
            }
        }
    }

    private func finish() {
        guard let continuation else { return }
        self.continuation = nil
        input.markAsFinished()
        continuation.resume()
    }
}

/// Checks a shrunk copy against its original before the original may be deleted.
nonisolated enum ShrinkVerification {
    /// Lengths within half a second or 1%, whichever is more (encoders can drop a trailing partial frame).
    static func durationsMatch(original: Double, copy: Double) -> Bool {
        guard original > 0, copy > 0, original.isFinite, copy.isFinite else { return false }
        return abs(original - copy) <= max(0.5, original * 0.01)
    }
}

/// Set once to stop every track's pump.
nonisolated final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}

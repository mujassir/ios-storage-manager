import Foundation
import AVFoundation
import CryptoKit
import Observation
import UIKit
import Vision

/// Finds videos that are copies of each other, on this iPhone:
/// - Exact copies: same length and resolution, then a hash of the first and last megabyte (and the size).
/// - Look-alikes (re-saved, re-downloaded, trimmed): Vision feature prints of a few frames, compared by distance.
/// What it learns about each video is saved by asset ID and modification date, so a later run only looks at
/// new or edited videos. Shrunk copies are left out: the Originals with Copies card handles those.
@Observable
final class DuplicateFinder {
    private(set) var groups: [DuplicateGroup] = []
    private(set) var isRunning = false
    /// Videos looked at so far in this run, of `total`.
    private(set) var processed = 0
    private(set) var total = 0
    /// Comparing the videos, after all of them were looked at.
    private(set) var isComparing = false
    private(set) var lastRun: Date?

    var hasRun: Bool { lastRun != nil }
    var fractionCompleted: Double { total == 0 ? 0 : Double(processed) / Double(total) }
    /// The video being looked at now, counting from 1, for "Checking video 3 of 40".
    var current: Int { min(processed + 1, max(total, 1)) }

    @ObservationIgnored private let photos: PhotoLibraryService
    @ObservationIgnored private let background: ContinuedProcessingCoordinator
    @ObservationIgnored private var cache: [String: DuplicateFingerprint] = [:]
    @ObservationIgnored private var cacheLoaded = false
    @ObservationIgnored private var task: Task<Void, Never>?
    /// The library changed during a run: run again when it ends.
    @ObservationIgnored private var pending: (videos: [VideoAsset], excluded: Set<String>)?

    @ObservationIgnored private let fileURL = URL.cachesDirectory.appending(path: "duplicate-fingerprints.plist")
    private static let lastRunKey = "duplicates.lastRun"

    init(photos: PhotoLibraryService, background: ContinuedProcessingCoordinator) {
        self.photos = photos
        self.background = background
        lastRun = UserDefaults.standard.object(forKey: Self.lastRunKey) as? Date
    }

    /// Looks for duplicates in `videos`, leaving out `excluded` (shrunk copies). `userInitiated` asks iOS to
    /// keep it going if the user leaves the app.
    func run(videos: [VideoAsset], excluding excluded: Set<String>, userInitiated: Bool) {
        if isRunning {
            pending = (videos, excluded)
            return
        }
        isRunning = true
        processed = 0
        total = 0
        if userInitiated {
            background.begin(title: String(localized: "Finding duplicates"),
                             subtitle: String(localized: "Checking your videos")) { [weak self] in
                self?.cancel()
            }
        }
        task = Task { [weak self] in
            await self?.perform(videos: videos.filter { !excluded.contains($0.id) }, userInitiated: userInitiated)
        }
    }

    /// Shrunk copies, left out of the search (they're paired with their originals on the Dashboard).
    static func shrunkCopyIDs(labels: ShrinkLabels, shrinker: VideoShrinkService) -> Set<String> {
        Set(labels.presets.keys).union(shrinker.record.copyPresets.keys)
    }

    func cancel() {
        task?.cancel()
        pending = nil
    }

    private func perform(videos: [VideoAsset], userInitiated: Bool) async {
        if !cacheLoaded {
            cache = await Self.loadCache(from: fileURL)
            cacheLoaded = true
        }
        // Forget videos that are gone or have changed.
        let ids = Set(videos.map(\.id))
        let byID = Dictionary(videos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        cache = cache.filter { id, entry in ids.contains(id) && byID[id].map(entry.isCurrent) == true }

        let candidates = Set(DuplicateGrouper.hashCandidates(in: videos).map(\.id))
        let needsHash = videos.filter { video in
            guard candidates.contains(video.id), video.isLocallyAvailable else { return false }
            let entry = cache[video.id]
            return entry?.contentHash == nil && entry?.hashUnavailable != true
        }
        let needsPrints = videos.filter { cache[$0.id]?.printsChecked != true }
        let work = Dictionary(grouping: needsHash.map { ($0, true) } + needsPrints.map { ($0, false) }, by: { $0.0.id })
        // Newest first: those are the likeliest to have fresh copies.
        let todo = videos.filter { work[$0.id] != nil }
            .sorted { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
        total = todo.count

        for (offset, video) in todo.enumerated() {
            if Task.isCancelled { break }
            var entry = cache[video.id] ?? DuplicateFingerprint(modificationDate: video.modificationDate, sizeBytes: video.sizeBytes)
            let jobs = work[video.id] ?? []
            let url = video.isLocallyAvailable ? await photos.localFileURL(for: video.id) : nil
            if jobs.contains(where: \.1) {
                if let url, let hash = await Self.contentHash(of: url, size: video.sizeBytes) {
                    entry.contentHash = hash
                } else {
                    entry.hashUnavailable = true
                }
            }
            if jobs.contains(where: { !$0.1 }) {
                var prints: [Data] = []
                if let url {
                    prints = await Self.framePrints(of: url, duration: video.durationSeconds)
                }
                if prints.isEmpty, let image = await photos.thumbnail(for: video.id, size: CGSize(width: 360, height: 360))?.cgImage,
                   let print = await Self.featurePrint(of: image) {
                    prints = [print]
                }
                entry.prints = prints
                entry.printsChecked = true
            }
            cache[video.id] = entry
            processed = offset + 1
            if userInitiated {
                background.update(fractionCompleted: fractionCompleted * 0.95,
                                  subtitle: String(localized: "Video \(processed) of \(total)"))
            }
            if offset % 25 == 24 { await saveCache() }
        }
        await saveCache()

        let cancelled = Task.isCancelled
        if !cancelled {
            isComparing = true
            let snapshot = cache
            groups = await Task.detached(priority: .utility) {
                let hashes = snapshot.compactMapValues(\.contentHash)
                let prints = snapshot.mapValues { $0.prints.map { DuplicateGrouper.floats(from: $0) } }
                return DuplicateGrouper.groups(in: videos, hashes: hashes, prints: prints)
            }.value
            isComparing = false
            lastRun = .now
            UserDefaults.standard.set(lastRun, forKey: Self.lastRunKey)
        }
        if userInitiated {
            if cancelled {
                background.finish(success: false)
            } else {
                background.complete(title: String(localized: "Finding duplicates"),
                                    subtitle: String(localized: "Done. Open Offload to review them."))
            }
        }
        isRunning = false
        task = nil
        if let next = pending {
            pending = nil
            run(videos: next.videos, excluding: next.excluded, userInitiated: false)
        }
    }

    // MARK: Cache

    private func saveCache() async {
        let snapshot = cache
        let url = fileURL
        await Task.detached(priority: .utility) {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            guard let data = try? encoder.encode(snapshot) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }.value
    }

    nonisolated private static func loadCache(from url: URL) async -> [String: DuplicateFingerprint] {
        await Task.detached(priority: .utility) {
            guard let data = try? Data(contentsOf: url),
                  let saved = try? PropertyListDecoder().decode([String: DuplicateFingerprint].self, from: data) else { return [:] }
            return saved
        }.value
    }

    // MARK: Hash

    /// Bytes read from each end of the file.
    nonisolated static let hashedBytes = 1024 * 1024

    /// SHA-256 of the size, the first megabyte and the last megabyte.
    nonisolated static func contentHash(of url: URL, size: Int64) async -> String? {
        await Task.detached(priority: .utility) { () -> String? in
            guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? handle.close() }
            var hasher = SHA256()
            guard let end = try? handle.seekToEnd() else { return nil }
            withUnsafeBytes(of: end.littleEndian) { hasher.update(bufferPointer: $0) }
            guard (try? handle.seek(toOffset: 0)) != nil,
                  let head = try? handle.read(upToCount: hashedBytes) else { return nil }
            hasher.update(data: head)
            if end > UInt64(hashedBytes) {
                guard (try? handle.seek(toOffset: max(UInt64(hashedBytes), end - UInt64(hashedBytes)))) != nil,
                      let tail = try? handle.read(upToCount: hashedBytes) else { return nil }
                hasher.update(data: tail)
            }
            return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        }.value
    }

    // MARK: Feature prints

    /// Where in the video frames are taken, as fractions of its length.
    nonisolated static let frameFractions: [Double] = [0.125, 0.375, 0.625, 0.875]

    nonisolated static func framePrints(of url: URL, duration: Double) async -> [Data] {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 360, height: 360)
        let tolerance = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        var prints: [Data] = []
        for fraction in frameFractions {
            if Task.isCancelled { break }
            let time = CMTime(seconds: duration * fraction, preferredTimescale: 600)
            guard let image = try? await generator.image(at: time).image,
                  let print = await featurePrint(of: image) else { continue }
            prints.append(print)
        }
        return prints
    }

    /// A unit-length feature print as Float32 bytes.
    nonisolated static func featurePrint(of image: CGImage) async -> Data? {
        // Fails in the Simulator ("Failed to create espresso context"), which then only finds exact copies.
        // Don't force the CPU there: its feature prints come out the same for every image.
        guard let observation = try? await GenerateImageFeaturePrintRequest().perform(on: image) else { return nil }
        let floats: [Float]
        switch observation.elementType {
        case .float:
            floats = DuplicateGrouper.floats(from: observation.data)
        case .double:
            floats = observation.data.withUnsafeBytes { Array($0.bindMemory(to: Double.self)) }.map(Float.init)
        @unknown default:
            return nil
        }
        guard !floats.isEmpty else { return nil }
        return DuplicateGrouper.data(from: DuplicateGrouper.normalized(floats))
    }
}

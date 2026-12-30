import Foundation
import CoreGraphics
import Observation
import Vision

/// Looks at photos on the device to find similar shots, blurry ones, and receipts and documents. Results are
/// saved by photo ID and modification date, so a later run only looks at new or edited photos. Photos that
/// are only in iCloud are left out: deleting them frees nothing here, and looking would download them.
@Observable
final class PhotoAnalyzer {
    private(set) var analyses: [String: PhotoAnalysis] = [:]
    private(set) var groups: [SimilarPhotoGroup] = []
    private(set) var isRunning = false
    private(set) var processed = 0
    private(set) var total = 0
    private(set) var lastRun: Date?

    var hasRun: Bool { lastRun != nil }
    var fractionCompleted: Double { total == 0 ? 0 : Double(processed) / Double(total) }

    @ObservationIgnored private let background: ContinuedProcessingCoordinator
    @ObservationIgnored private var cacheLoaded = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var pending: [PhotoAsset]?
    @ObservationIgnored private let fileURL = URL.cachesDirectory.appending(path: "photo-analysis.plist")
    private static let lastRunKey = "photoAnalysis.lastRun"
    /// Photos looked at side by side.
    private static let batchSize = 4

    init(background: ContinuedProcessingCoordinator) {
        self.background = background
        lastRun = UserDefaults.standard.object(forKey: Self.lastRunKey) as? Date
    }

    /// Groups that still have something to delete, without photos that left the library since.
    func currentGroups(in library: [PhotoAsset]) -> [SimilarPhotoGroup] {
        guard !groups.isEmpty else { return [] }
        let ids = Set(library.map(\.id))
        return groups.filter { $0.photos.allSatisfy { ids.contains($0.id) } }
    }

    /// `userInitiated` asks iOS to keep it going if the user leaves the app.
    func run(photos: [PhotoAsset], userInitiated: Bool) {
        if isRunning {
            pending = photos
            return
        }
        isRunning = true
        processed = 0
        total = 0
        if userInitiated {
            background.begin(title: String(localized: "Checking photos"),
                             subtitle: String(localized: "Looking for similar and blurry photos")) { [weak self] in
                self?.cancel()
            }
        }
        task = Task { [weak self] in await self?.perform(photos.filter(\.isLocallyAvailable), userInitiated: userInitiated) }
    }

    func cancel() {
        task?.cancel()
        pending = nil
    }

    private func perform(_ photos: [PhotoAsset], userInitiated: Bool) async {
        if !cacheLoaded {
            analyses = await Self.loadCache(from: fileURL)
            cacheLoaded = true
        }
        let byID = Dictionary(photos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        analyses = analyses.filter { id, entry in byID[id].map(entry.isCurrent) == true }

        let needsPrint = await Task.detached(priority: .utility) { SimilarPhotoGrouper.candidates(in: photos) }.value
        let todo = photos.filter { photo in
            guard let entry = analyses[photo.id] else { return true }
            return needsPrint.contains(photo.id) && !entry.printChecked
        }
        total = todo.count

        var results: [String: PhotoAnalysis] = [:]
        for start in stride(from: 0, to: todo.count, by: Self.batchSize) {
            if Task.isCancelled { break }
            let batch = todo[start..<min(start + Self.batchSize, todo.count)]
            await withTaskGroup(of: (String, PhotoAnalysis).self) { group in
                for photo in batch {
                    let wantsPrint = needsPrint.contains(photo.id)
                    group.addTask { (photo.id, await Self.analyze(photo, wantsPrint: wantsPrint)) }
                }
                for await (id, analysis) in group { results[id] = analysis }
            }
            processed = start + batch.count
            if userInitiated {
                background.update(fractionCompleted: fractionCompleted * 0.95,
                                  subtitle: String(localized: "Photo \(processed) of \(total)"))
            }
            // Published in steps: every change redraws the screens that count these.
            if results.count >= 200 {
                analyses.merge(results) { $1 }
                results = [:]
                await saveCache()
            }
        }
        analyses.merge(results) { $1 }
        await saveCache()

        let cancelled = Task.isCancelled
        if !cancelled {
            let known = analyses
            groups = await Task.detached(priority: .utility) { SimilarPhotoGrouper.groups(in: photos, analyses: known) }.value
            lastRun = .now
            UserDefaults.standard.set(lastRun, forKey: Self.lastRunKey)
        }
        if userInitiated {
            if cancelled {
                background.finish(success: false)
            } else {
                background.complete(title: String(localized: "Checking photos"),
                                    subtitle: String(localized: "Done. Open Offload to review them."))
            }
        }
        isRunning = false
        task = nil
        if let next = pending {
            pending = nil
            run(photos: next, userInitiated: false)
        }
    }

    // MARK: One photo

    @concurrent nonisolated private static func analyze(_ photo: PhotoAsset, wantsPrint: Bool) async -> PhotoAnalysis {
        var analysis = PhotoAnalysis(modificationDate: photo.modificationDate)
        analysis.printChecked = wantsPrint
        guard let image = await PhotoLibraryService.analysisImage(for: photo.id, side: 512) else { return analysis }
        analysis.sharpness = sharpness(of: image)
        // Vision fails in the Simulator; then only the sharpness is known.
        if !photo.isScreenshot, let look = try? await CalculateImageAestheticsScoresRequest().perform(on: image) {
            analysis.aestheticScore = Double(look.overallScore)
            analysis.isUtility = look.isUtility
        }
        if wantsPrint, let print = await DuplicateFinder.featurePrint(of: image) {
            analysis.print = CompactPrint.encode(DuplicateGrouper.floats(from: print))
        }
        return analysis
    }

    nonisolated private static func sharpness(of image: CGImage) -> Double? {
        let scale = min(1, 384 / Double(max(image.width, image.height)))
        let width = Int(Double(image.width) * scale), height = Int(Double(image.height) * scale)
        guard width > 2, height > 2 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? Sharpness.laplacianVariance(pixels, width: width, height: height) : nil
    }

    // MARK: Cache

    private func saveCache() async {
        let snapshot = analyses
        let url = fileURL
        await Task.detached(priority: .utility) {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            guard let data = try? encoder.encode(snapshot) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }.value
    }

    private static func loadCache(from url: URL) async -> [String: PhotoAnalysis] {
        await Task.detached(priority: .utility) {
            guard let data = try? Data(contentsOf: url),
                  let saved = try? PropertyListDecoder().decode([String: PhotoAnalysis].self, from: data) else { return [:] }
            return saved
        }.value
    }
}

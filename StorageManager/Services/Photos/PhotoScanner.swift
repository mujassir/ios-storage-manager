import Foundation
import Observation

/// Holds the latest scan of the photos (videos have `LibraryScanner`). It runs after each video scan, in the
/// background; what it read is saved, so only new and edited photos are read next time.
@Observable
final class PhotoScanner {
    private(set) var photos: [PhotoAsset] = []
    private(set) var isScanning = false
    private(set) var processed = 0
    private(set) var total = 0
    private(set) var lastScan: Date?

    @ObservationIgnored private let library: PhotoLibraryService
    @ObservationIgnored private var needsRescan = false
    @ObservationIgnored private var cacheLoaded = false
    /// When every photo was last read afresh. iOS moves originals to iCloud without marking the photo as
    /// changed, so what's on the iPhone has to be read again now and then.
    @ObservationIgnored private var lastFullRead: Date?
    private static let fullReadInterval: TimeInterval = 12 * 3600
    @ObservationIgnored private let fileURL = URL.cachesDirectory.appending(path: "photo-scan.plist")

    private nonisolated struct Saved: Codable, Sendable {
        var lastFullRead: Date?
        var photos: [PhotoAsset]
    }

    init(library: PhotoLibraryService) {
        self.library = library
    }

    var onPhoneBytes: Int64 { photos.reduce(0) { $0 + ($1.isLocallyAvailable ? $1.sizeBytes : 0) } }

    func scan() async {
        guard !isScanning else {
            needsRescan = true
            return
        }
        isScanning = true
        defer { isScanning = false }
        if !cacheLoaded {
            cacheLoaded = true
            if let saved = await Self.load(from: fileURL) {
                photos = saved.photos
                lastFullRead = saved.lastFullRead
            }
        }
        repeat {
            needsRescan = false
            let isFull = lastFullRead.map { Date.now.timeIntervalSince($0) > Self.fullReadInterval } ?? true
            let known = isFull ? [:] : Dictionary(photos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            processed = 0
            total = 0
            guard let found = try? await library.scanPhotos(known: known, progress: { @Sendable [weak self] read, all in
                Task { @MainActor in
                    self?.processed = read
                    self?.total = all
                }
            }) else { return }
            photos = found
            if isFull { lastFullRead = .now }
            lastScan = .now
            await Self.save(Saved(lastFullRead: lastFullRead, photos: found), to: fileURL)
        } while needsRescan
    }

    private static func load(from url: URL) async -> Saved? {
        await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? PropertyListDecoder().decode(Saved.self, from: data)
        }.value
    }

    private static func save(_ saved: Saved, to url: URL) async {
        await Task.detached(priority: .utility) {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            guard let data = try? encoder.encode(saved) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }.value
    }
}

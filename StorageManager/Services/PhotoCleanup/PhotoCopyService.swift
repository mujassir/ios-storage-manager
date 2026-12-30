import Foundation
import Observation

/// Replaces photos with smaller ones: a HEIC copy, or a Live Photo's still. Each copy is checked and saved to
/// Photos first; the originals are then deleted together, with one iOS confirmation. If the user declines,
/// or the app closes first, both stay and the Photos screen offers to finish.
@Observable
final class PhotoCopyService {
    enum Operation: Equatable {
        case shrink(PhotoShrinkPreset)
        case still
    }

    struct Pair: Codable, Equatable {
        let originalID: String
        let copyID: String
        let savedBytes: Int64
    }

    struct Summary: Equatable {
        var copies = 0
        var savedBytes: Int64 = 0
        var skipped = 0
        var failed = 0
        /// The originals were deleted (the user confirmed).
        var deleted = false
        var message: String?
    }

    private(set) var isRunning = false
    private(set) var processed = 0
    private(set) var total = 0
    private(set) var summary: Summary?
    /// Copies whose originals are still in Photos.
    private(set) var waiting: [Pair] = []
    /// Every copy made here, so none is offered for shrinking again.
    private(set) var copyIDs: Set<String> = []

    var fractionCompleted: Double { total == 0 ? 0 : Double(processed) / Double(total) }

    @ObservationIgnored private let photos: PhotoLibraryService
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var task: Task<Void, Never>?
    private static let waitingKey = "photoCopies.waiting"
    private static let copiesKey = "photoCopies.ids"

    init(photos: PhotoLibraryService, defaults: UserDefaults = SharedContainer.defaults) {
        self.photos = photos
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.waitingKey), let saved = try? JSONDecoder().decode([Pair].self, from: data) {
            waiting = saved
        }
        copyIDs = Set(defaults.stringArray(forKey: Self.copiesKey) ?? [])
    }

    func start(_ batch: [PhotoAsset], operation: Operation) {
        guard !isRunning, !batch.isEmpty else { return }
        isRunning = true
        processed = 0
        total = batch.count
        summary = nil
        task = Task { [weak self] in await self?.run(batch, operation: operation) }
    }

    /// Stops after the photo being worked on. Copies already saved stay, and their originals can be deleted.
    func cancel() { task?.cancel() }

    func dismissSummary() { summary = nil }

    private func run(_ batch: [PhotoAsset], operation: Operation) async {
        var result = Summary()
        let alreadyCopied = Set(waiting.map(\.originalID))
        for photo in batch {
            if Task.isCancelled { break }
            if alreadyCopied.contains(photo.id) {
                processed += 1
                continue
            }
            do {
                if let pair = try await copy(photo, operation: operation) {
                    result.copies += 1
                    result.savedBytes += pair.savedBytes
                } else {
                    result.skipped += 1
                }
            } catch {
                result.failed += 1
                result.message = error.localizedDescription
            }
            processed += 1
        }
        isRunning = false
        task = nil
        if !waiting.isEmpty {
            result.deleted = (try? await deleteWaitingOriginals()) != nil
        }
        summary = result
    }

    /// Makes, checks and saves one copy. Nil when it wouldn't be worth it.
    private func copy(_ photo: PhotoAsset, operation: Operation) async throws -> Pair? {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PhotoCopy/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let file: URL
        let bytes: Int64
        switch operation {
        case .shrink(let preset):
            file = directory.appending(path: "copy.heic")
            bytes = try await PhotoEncoder.encode(try await photos.photoData(for: photo.id), preset: preset, to: file)
            guard PhotoShrinkEstimate.isWorthIt(original: photo.sizeBytes, copy: bytes) else { return nil }
        case .still:
            file = try await photos.exportStill(for: photo.id, to: directory)
            bytes = try FileHasher.fileSize(of: file)
            guard bytes > 0, bytes < photo.sizeBytes else { return nil }
        }
        let stem = (photo.filename as NSString).deletingPathExtension
        let copyID = try await photos.savePhoto(
            fileURL: file, filename: "\(stem).\(file.pathExtension)", creationDate: photo.creationDate,
            latitude: photo.latitude, longitude: photo.longitude, copying: photo.id)
        guard photos.asset(for: copyID) != nil else { throw PhotoEncoder.Failure.checkFailed }
        let pair = Pair(originalID: photo.id, copyID: copyID, savedBytes: photo.sizeBytes - bytes)
        waiting.append(pair)
        copyIDs.insert(copyID)
        save()
        return pair
    }

    // MARK: Originals

    /// Copies whose original is still in the library.
    func waitingOriginals(in library: [PhotoAsset]) -> [Pair] {
        let ids = Set(library.map(\.id))
        return waiting.filter { ids.contains($0.originalID) }
    }

    /// Deletes originals whose copy is still in Photos. Throws if the user declines; then nothing changes.
    func deleteWaitingOriginals() async throws {
        let ready = waiting.filter { photos.asset(for: $0.copyID) != nil && photos.asset(for: $0.originalID) != nil }
        if !ready.isEmpty { try await photos.deleteAssets(withIdentifiers: ready.map(\.originalID)) }
        waiting = []
        save()
    }

    /// Stops offering to delete these originals.
    func keepOriginals() {
        waiting = []
        save()
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(waiting), forKey: Self.waitingKey)
        defaults.set(Array(copyIDs), forKey: Self.copiesKey)
    }
}

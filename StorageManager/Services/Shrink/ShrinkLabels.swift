import Foundation
import Observation

/// Shrink labels read from video files, for the dot on shrunk copies and the Shrunk filter.
///
/// The label lives in each file (see `ShrinkMarker`), so it's read as rows appear and by a background sweep
/// after each library scan, one file at a time, and kept in memory for this launch. Only videos stored on the iPhone are read (just the file's header).
/// iCloud-only videos aren't downloaded for this, so they show no dot until they're on the iPhone.
@Observable
final class ShrinkLabels {
    /// Video ID → the preset that made it, for videos read so far that are shrunk copies.
    private(set) var presets: [String: ShrinkPreset] = [:]
    /// Videos on the iPhone whose label hasn't been read yet by the background sweep.
    private(set) var remainingCount = 0

    /// IDs of videos known to be shrunk copies.
    var shrunkIDs: Set<String> { Set(presets.keys) }

    @ObservationIgnored private let photos: PhotoLibraryService
    @ObservationIgnored private var checked: Set<String> = []
    @ObservationIgnored private var inFlight: [String: Task<ShrinkPreset?, Never>] = [:]
    @ObservationIgnored private var sweep: Task<Void, Never>?

    init(photos: PhotoLibraryService) {
        self.photos = photos
    }

    func preset(for id: String) -> ShrinkPreset? { presets[id] }

    /// Reads the video's label once per launch; later calls return the cached result.
    @discardableResult
    func check(_ video: VideoAsset) async -> ShrinkPreset? {
        if checked.contains(video.id) { return presets[video.id] }
        // Not marked as checked: once the video is downloaded, the next look reads it.
        guard video.isLocallyAvailable else { return nil }
        if let task = inFlight[video.id] { return await task.value }
        let photos = photos
        let id = video.id
        let task = Task { await photos.shrinkLabel(for: id) }
        inFlight[id] = task
        let preset = await task.value
        inFlight[id] = nil
        checked.insert(id)
        presets[id] = preset
        return preset
    }

    /// Reads the labels of every video on the iPhone not read yet, one at a time, for the Shrunk filter.
    /// Called after each library scan; a new call replaces a sweep still running.
    func checkAll(_ videos: [VideoAsset]) {
        sweep?.cancel()
        let pending = videos.filter { $0.isLocallyAvailable && !checked.contains($0.id) }
        remainingCount = pending.count
        guard !pending.isEmpty else { return }
        sweep = Task { [weak self] in
            for video in pending {
                guard let self, !Task.isCancelled else { return }
                await self.check(video)
                self.remainingCount = max(0, self.remainingCount - 1)
                // Leave room for scrolling and thumbnails between reads.
                await Task.yield()
            }
        }
    }

    /// A copy Shrink just saved: known without reading its file.
    func record(copyID: String, preset: ShrinkPreset) {
        checked.insert(copyID)
        presets[copyID] = preset
    }
}

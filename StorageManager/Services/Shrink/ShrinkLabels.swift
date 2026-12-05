import Foundation
import Observation

/// Shrink labels read from video files, so the Videos list can mark shrunk copies with a dot.
///
/// The label lives in each file (see `ShrinkMarker`), so it's read lazily, one row at a time as rows appear,
/// and kept in memory for this launch. Only videos stored on the iPhone are read (just the file's header).
/// iCloud-only videos aren't downloaded for this, so they show no dot until they're on the iPhone.
@Observable
final class ShrinkLabels {
    /// Video ID → the preset that made it, for videos read so far that are shrunk copies.
    private(set) var presets: [String: ShrinkPreset] = [:]

    @ObservationIgnored private let photos: PhotoLibraryService
    @ObservationIgnored private var checked: Set<String> = []
    @ObservationIgnored private var inFlight: [String: Task<ShrinkPreset?, Never>] = [:]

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

    /// A copy Shrink just saved: known without reading its file.
    func record(copyID: String, preset: ShrinkPreset) {
        checked.insert(copyID)
        presets[copyID] = preset
    }
}

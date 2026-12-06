import Foundation
import Observation
import Photos

/// Holds the latest scan of the Photos library for the Dashboard and Videos screens. After the first scan it
/// follows Photos: any change (a shrunk copy saved, originals deleted, edits in the Photos app) rescans.
@Observable
final class LibraryScanner {
    private(set) var videos: [VideoAsset] = []
    private(set) var isScanning = false
    private(set) var lastScan: Date?
    private(set) var errorMessage: String?
    private(set) var deviceStorage = DeviceStorage.current()

    @ObservationIgnored private let photos: PhotoLibraryService
    @ObservationIgnored private var changeRelay: PhotosChangeRelay?
    @ObservationIgnored private var pendingRescan: Task<Void, Never>?
    /// Photos changed during a scan: scan again when it ends.
    @ObservationIgnored private var needsRescan = false

    init(photos: PhotoLibraryService) {
        self.photos = photos
    }

    var totalVideoBytes: Int64 { videos.reduce(0) { $0 + $1.sizeBytes } }
    var reclaimableBytes: Int64 { videos.filter(\.isLocallyAvailable).reduce(0) { $0 + $1.sizeBytes } }

    func bytes(matching filter: VideoFilter) -> Int64 {
        videos.filter(filter.matches).reduce(0) { $0 + $1.sizeBytes }
    }

    func count(matching filter: VideoFilter) -> Int {
        videos.filter(filter.matches).count
    }

    func scan() async {
        guard !isScanning else {
            needsRescan = true
            return
        }
        isScanning = true
        repeat {
            needsRescan = false
            do {
                videos = try await photos.scanVideos()
                errorMessage = nil
                lastScan = .now
                observeChanges()
            } catch {
                errorMessage = error.localizedDescription
            }
            deviceStorage = DeviceStorage.current()
        } while needsRescan
        isScanning = false
    }

    /// Starts following Photos, once it can be read (registering earlier could ask for access too soon).
    private func observeChanges() {
        guard changeRelay == nil else { return }
        let relay = PhotosChangeRelay { [weak self] in
            Task { @MainActor in self?.photosChanged() }
        }
        PHPhotoLibrary.shared().register(relay)
        changeRelay = relay
    }

    /// A batch of saves or deletes sends several changes: wait for them to settle, then scan once.
    private func photosChanged() {
        pendingRescan?.cancel()
        pendingRescan = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await self?.scan()
        }
    }
}

/// Passes Photos' change notifications (sent on a background queue) to the scanner.
nonisolated private final class PhotosChangeRelay: NSObject, PHPhotoLibraryChangeObserver, Sendable {
    private let onChange: @Sendable () -> Void

    init(onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        onChange()
    }
}

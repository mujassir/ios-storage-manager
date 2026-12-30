import Foundation
import Photos
import AVFoundation
import UIKit
import Observation

enum PhotoLibraryError: LocalizedError {
    case notAuthorized
    case assetNotFound
    case noVideoResource
    case noPhotoResource
    case thumbnailFailed

    var errorDescription: String? {
        switch self {
        case .notAuthorized: String(localized: "Offload needs access to your Photos library. You can allow it in Settings.")
        case .assetNotFound: String(localized: "This video is no longer in your Photos library.")
        case .noVideoResource: String(localized: "Couldn't read the original video file.")
        case .noPhotoResource: String(localized: "Couldn't read the original photo.")
        case .thumbnailFailed: String(localized: "Couldn't create a thumbnail.")
        }
    }
}

/// Everything the app does with PhotoKit.
@Observable
final class PhotoLibraryService {
    @ObservationIgnored private let imageManager = PHCachingImageManager()
    /// Counts what's waiting in Recently Deleted after each deletion.
    @ObservationIgnored let recentlyDeleted: RecentlyDeletedTracker

    init(recentlyDeleted: RecentlyDeletedTracker) {
        self.recentlyDeleted = recentlyDeleted
    }

    // MARK: Authorization

    var authorizationStatus: PHAuthorizationStatus { PHPhotoLibrary.authorizationStatus(for: .readWrite) }

    func requestAuthorization() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    // MARK: Scan

    /// Lists every video with its real file size, largest first. Runs off the main thread.
    func scanVideos() async throws -> [VideoAsset] {
        let status = authorizationStatus
        guard status == .authorized || status == .limited else { throw PhotoLibraryError.notAuthorized }
        return await Task.detached(priority: .userInitiated) { Self.scanSynchronously() }.value
    }

    nonisolated private static func scanSynchronously() -> [VideoAsset] {
        let options = PHFetchOptions()
        options.includeHiddenAssets = false
        let result = PHAsset.fetchAssets(with: .video, options: options)
        var videos: [VideoAsset] = []
        videos.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            videos.append(makeVideoAsset(from: asset))
        }
        return videos.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    nonisolated private static func makeVideoAsset(from asset: PHAsset) -> VideoAsset {
        let resource = primaryVideoResource(for: asset)
        // `fileSize` and `locallyAvailable` aren't public properties, but are the only way to read the real
        // size without downloading. Fall back to an estimate (≈ 1.5 MB/s, typical 1080p HEVC).
        let size = (resource?.value(forKey: "fileSize") as? NSNumber)?.int64Value
            ?? Int64(asset.duration * 1_500_000)
        let local = (resource?.value(forKey: "locallyAvailable") as? NSNumber)?.boolValue ?? true
        return VideoAsset(
            id: asset.localIdentifier,
            filename: resource?.originalFilename ?? "Video.mov",
            sizeBytes: size,
            durationSeconds: asset.duration,
            pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight,
            creationDate: asset.creationDate,
            latitude: asset.location?.coordinate.latitude,
            longitude: asset.location?.coordinate.longitude,
            isScreenRecording: asset.mediaSubtypes.contains(.videoScreenRecording),
            isFavorite: asset.isFavorite,
            isLocallyAvailable: local,
            isHighFrameRate: asset.mediaSubtypes.contains(.videoHighFrameRate),
            isCinematic: asset.mediaSubtypes.contains(.videoCinematic),
            modificationDate: asset.modificationDate
        )
    }

    /// The edited version if there is one (that's what the user sees in Photos), otherwise the original.
    nonisolated static func primaryVideoResource(for asset: PHAsset) -> PHAssetResource? {
        let resources = PHAssetResource.assetResources(for: asset)
        // The transfer engine moves photos too (see `movablePhoto`).
        if asset.mediaType == .image { return primaryPhotoResource(in: resources) }
        return resources.first { $0.type == .fullSizeVideo }
            ?? resources.first { $0.type == .video }
            ?? resources.first { $0.type == .pairedVideo }
    }

    func asset(for identifier: String) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject
    }

    // MARK: Export original

    /// Writes the original video bytes (no re-encoding, metadata intact) to `directory`.
    /// Downloads from iCloud first if needed.
    func exportOriginal(_ video: VideoAsset, to directory: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let asset = asset(for: video.id) else { throw PhotoLibraryError.assetNotFound }
        guard let resource = Self.primaryVideoResource(for: asset) else { throw PhotoLibraryError.noVideoResource }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appending(path: CloudPaths.sanitize(resource.originalFilename).isEmpty ? "video.mov" : CloudPaths.sanitize(resource.originalFilename))
        try? FileManager.default.removeItem(at: destination)

        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        options.progressHandler = { @Sendable fraction in progress(fraction) }
        try await PHAssetResourceManager.default().writeData(for: resource, toFile: destination, options: options)
        return destination
    }

    // MARK: Stream from iCloud

    /// The exact byte size of the original, or nil when PhotoKit doesn't say (then the video can't be
    /// streamed, because providers need the size before the first byte).
    func exactOriginalSize(of video: VideoAsset) -> Int64? {
        guard let asset = asset(for: video.id), let resource = Self.primaryVideoResource(for: asset),
              let size = (resource.value(forKey: "fileSize") as? NSNumber)?.int64Value, size > 0 else { return nil }
        return size
    }

    /// Starts downloading the original from iCloud Photos into a `SegmentSpool` in `directory`, which a
    /// provider uploads from while it arrives. Close the spool when done; that also stops the download.
    func openICloudStream(for video: VideoAsset, size: Int64, checksumKind: ChecksumKind, directory: URL) throws -> SegmentSpool {
        guard let asset = asset(for: video.id) else { throw PhotoLibraryError.assetNotFound }
        guard let resource = Self.primaryVideoResource(for: asset) else { throw PhotoLibraryError.noVideoResource }
        let spool = try SegmentSpool(size: size, checksumKind: checksumKind, directory: directory)
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        let requestID = PHAssetResourceManager.default().requestData(
            for: resource, options: options,
            dataReceivedHandler: { @Sendable data in spool.append(data) },
            completionHandler: { @Sendable error in spool.finish(error: error) }
        )
        spool.setStopProducer { PHAssetResourceManager.default().cancelDataRequest(requestID) }
        return spool
    }

    // MARK: Shrink label

    /// The preset in the video's Shrink label (written into every shrunk copy's file), or nil if it has none.
    /// Only reads videos stored on the iPhone (just the file's header, no download); nil for iCloud-only ones,
    /// which the encoder checks after downloading.
    func shrinkLabel(for identifier: String) async -> ShrinkPreset? {
        guard let asset = asset(for: identifier) else { return nil }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = false
        options.version = .original
        options.deliveryMode = .highQualityFormat
        let once = OnceFlag()
        let box: HandOff<AVAsset?> = await withCheckedContinuation { continuation in
            imageManager.requestAVAsset(forVideo: asset, options: options) { @Sendable avAsset, _, _ in
                guard once.claim() else { return }
                continuation.resume(returning: HandOff(value: avAsset))
            }
        }
        guard let urlAsset = box.value as? AVURLAsset,
              let metadata = try? await urlAsset.load(.metadata) else { return nil }
        return await VideoReencoder.shrinkLabel(in: metadata)
    }

    // MARK: Local file

    /// The file of the version shown in Photos, when it's stored on this iPhone (no download). Nil for
    /// iCloud-only videos and for videos Photos plays from edit data (slow-motion), which have no single file.
    func localFileURL(for identifier: String) async -> URL? {
        guard let asset = asset(for: identifier) else { return nil }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = false
        options.version = .current
        options.deliveryMode = .highQualityFormat
        let once = OnceFlag()
        return await withCheckedContinuation { continuation in
            imageManager.requestAVAsset(forVideo: asset, options: options) { @Sendable avAsset, _, _ in
                guard once.claim() else { return }
                continuation.resume(returning: (avAsset as? AVURLAsset)?.url)
            }
        }
    }

    // MARK: Playback

    /// A player item for a video in the library. When the original is only in iCloud Photos it streams,
    /// starting right away, instead of downloading the whole file first (which `requestAVAsset` would do).
    func playerItem(for identifier: String) async throws -> AVPlayerItem {
        guard let asset = asset(for: identifier) else { throw PhotoLibraryError.assetNotFound }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        options.version = .current
        let once = OnceFlag()
        let box: HandOff<AVPlayerItem> = try await withCheckedThrowingContinuation { continuation in
            imageManager.requestPlayerItem(forVideo: asset, options: options) { @Sendable item, info in
                guard once.claim() else { return }
                if let item {
                    continuation.resume(returning: HandOff(value: item))
                } else {
                    continuation.resume(throwing: (info?[PHImageErrorKey] as? Error) ?? PhotoLibraryError.noVideoResource)
                }
            }
        }
        return box.value
    }

    // MARK: Thumbnails

    func thumbnail(for identifier: String, size: CGSize) async -> UIImage? {
        guard let asset = asset(for: identifier) else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        let once = OnceFlag()
        return await withCheckedContinuation { continuation in
            imageManager.requestImage(for: asset, targetSize: size, contentMode: .aspectFill, options: options) { @Sendable image, info in
                // Opportunistic delivery calls back first with a blurry preview; wait for the final image.
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                guard !degraded || image == nil, once.claim() else { return }
                continuation.resume(returning: image)
            }
        }
    }

    /// Small JPEG stored in the catalog (synced via CloudKit, so keep it ~30 KB).
    func catalogThumbnailJPEG(for identifier: String) async -> Data? {
        await thumbnail(for: identifier, size: CGSize(width: 360, height: 360))?.jpegData(compressionQuality: 0.6)
    }

    // MARK: Delete & restore

    /// Deletes videos in one batch, so the user sees a single iOS confirmation.
    /// iOS moves them to Recently Deleted; space is freed once that album is emptied (or after 30 days).
    func deleteVideos(withIdentifiers identifiers: [String]) async throws {
        try await deleteAssets(withIdentifiers: identifiers)
    }

    /// The same for photos and videos alike.
    func deleteAssets(withIdentifiers identifiers: [String]) async throws {
        guard !identifiers.isEmpty else { return }
        let bytes = await Self.localBytes(of: identifiers)
        try await PHPhotoLibrary.shared().performChanges { @Sendable in
            let options = PHFetchOptions()
            options.includeHiddenAssets = true
            options.includeAllBurstAssets = true
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: options)
            PHAssetChangeRequest.deleteAssets(assets)
        }
        recentlyDeleted.recordDeletion(bytes: bytes, count: identifiers.count)
    }

    /// Saves a downloaded video back into Photos at its original date and location.
    /// Returns the new asset's local identifier.
    @discardableResult
    func saveVideoToLibrary(fileURL: URL, originalFilename: String, creationDate: Date?, latitude: Double?, longitude: Double?) async throws -> String? {
        let status = authorizationStatus
        guard status == .authorized || status == .limited else { throw PhotoLibraryError.notAuthorized }
        let identifierBox = IdentifierBox()
        try await PHPhotoLibrary.shared().performChanges { @Sendable in
            let request = PHAssetCreationRequest.forAsset()
            request.creationDate = creationDate
            if let latitude, let longitude {
                request.location = CLLocation(latitude: latitude, longitude: longitude)
            }
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = originalFilename
            options.shouldMoveFile = true
            request.addResource(with: .video, fileURL: fileURL, options: options)
            identifierBox.value = request.placeholderForCreatedAsset?.localIdentifier
        }
        return identifierBox.value
    }

    /// Saves a shrunk copy as a new video next to the original, with the original's date, place, favorite and
    /// hidden state, and in the same albums (those the app may add to; shared albums can't be changed).
    /// The file is moved into Photos. Returns the new asset's local identifier.
    func saveShrunkCopy(fileURL: URL, of video: VideoAsset) async throws -> String {
        let status = authorizationStatus
        guard status == .authorized || status == .limited else { throw PhotoLibraryError.notAuthorized }
        guard let original = asset(for: video.id) else { throw PhotoLibraryError.assetNotFound }
        var albums: [PHAssetCollection] = []
        PHAssetCollection.fetchAssetCollectionsContaining(original, with: .album, options: nil)
            .enumerateObjects { collection, _, _ in
                if collection.canPerform(.addContent) { albums.append(collection) }
            }
        let albumsBox = UncheckedSendableBox(albums)
        let creationDate = original.creationDate ?? video.creationDate
        let coordinate = original.location?.coordinate
        let latitude = coordinate?.latitude ?? video.latitude
        let longitude = coordinate?.longitude ?? video.longitude
        let isFavorite = original.isFavorite
        let isHidden = original.isHidden
        let filename = video.filename
        let identifierBox = IdentifierBox()
        try await PHPhotoLibrary.shared().performChanges { @Sendable in
            let request = PHAssetCreationRequest.forAsset()
            request.creationDate = creationDate
            if let latitude, let longitude {
                request.location = CLLocation(latitude: latitude, longitude: longitude)
            }
            request.isFavorite = isFavorite
            request.isHidden = isHidden
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = filename
            options.shouldMoveFile = true
            request.addResource(with: .video, fileURL: fileURL, options: options)
            guard let placeholder = request.placeholderForCreatedAsset else { return }
            identifierBox.value = placeholder.localIdentifier
            for album in albumsBox.value {
                PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
            }
        }
        guard let identifier = identifierBox.value else { throw PhotoLibraryError.noVideoResource }
        return identifier
    }
}

/// Passes the placeholder identifier out of PhotoKit's change block.
nonisolated final class IdentifierBox: @unchecked Sendable {
    var value: String?
}

/// Makes sure a continuation is resumed exactly once from a callback that may fire several times.
nonisolated final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.withLock {
            if claimed { return false }
            claimed = true
            return true
        }
    }
}

/// Carries a value PhotoKit hands over once and never touches again across the callback boundary.
nonisolated private struct HandOff<Value>: @unchecked Sendable {
    nonisolated(unsafe) let value: Value
}

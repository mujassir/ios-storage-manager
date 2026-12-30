import Foundation
import Photos
import UIKit

/// Photos (as opposed to videos): scan, albums, export and saving smaller copies.
extension PhotoLibraryService {
    // MARK: Scan

    /// Lists every photo with its real size, newest first. Photos in `known` that haven't changed aren't read
    /// again. Runs off the main thread; `progress` gets (read, total).
    func scanPhotos(known: [String: PhotoAsset], progress: @escaping @Sendable (Int, Int) -> Void) async throws -> [PhotoAsset] {
        let status = authorizationStatus
        guard status == .authorized || status == .limited else { throw PhotoLibraryError.notAuthorized }
        return await Task.detached(priority: .utility) {
            let options = PHFetchOptions()
            options.includeHiddenAssets = false
            // Every photo of a burst takes space, not just the one Photos shows.
            options.includeAllBurstAssets = true
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            let result = PHAsset.fetchAssets(with: .image, options: options)
            let total = result.count
            var photos: [PhotoAsset] = []
            photos.reserveCapacity(total)
            for index in 0..<total {
                if index % 250 == 0 { progress(index, total) }
                autoreleasepool {
                    let asset = result.object(at: index)
                    if let old = known[asset.localIdentifier], old.modificationDate == asset.modificationDate,
                       old.isFavorite == asset.isFavorite, old.isBurstRepresentative == asset.representsBurst {
                        photos.append(old)
                    } else {
                        photos.append(Self.makePhotoAsset(from: asset))
                    }
                }
            }
            return photos
        }.value
    }

    nonisolated static func makePhotoAsset(from asset: PHAsset) -> PhotoAsset {
        let resources = PHAssetResource.assetResources(for: asset)
        let still = primaryPhotoResource(in: resources)
        // The same undocumented keys the video scan uses; see `makeVideoAsset`.
        func size(_ resource: PHAssetResource) -> Int64 { (resource.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0 }
        let stillBytes = still.map(size) ?? 0
        let total = resources.reduce(Int64(0)) { $0 + size($1) }
        let local = (still?.value(forKey: "locallyAvailable") as? NSNumber)?.boolValue ?? true
        let originalName = resources.first { $0.type == .photo }?.originalFilename ?? still?.originalFilename ?? "Photo.heic"
        // An edited photo's file is called "FullSizeRender.jpg": keep the original's name, with the edit's type.
        let filename = still.map { still in
            let ext = (still.originalFilename as NSString).pathExtension
            let stem = (originalName as NSString).deletingPathExtension
            return ext.isEmpty ? stem : "\(stem).\(ext)"
        } ?? originalName
        let isLive = asset.mediaSubtypes.contains(.photoLive)
        return PhotoAsset(
            id: asset.localIdentifier,
            filename: filename,
            format: PhotoAsset.Format(typeIdentifier: still?.uniformTypeIdentifier ?? ""),
            // Without sizes, a rough one from the resolution, so the photo still counts.
            sizeBytes: total > 0 ? total : Int64(asset.pixelWidth * asset.pixelHeight / 5),
            stillBytes: stillBytes > 0 ? stillBytes : Int64(asset.pixelWidth * asset.pixelHeight / 5),
            pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight,
            creationDate: asset.creationDate,
            modificationDate: asset.modificationDate,
            latitude: asset.location?.coordinate.latitude,
            longitude: asset.location?.coordinate.longitude,
            isFavorite: asset.isFavorite,
            isLocallyAvailable: local,
            isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
            isLivePhoto: isLive,
            hasLiveEffect: isLive && asset.playbackStyle != .livePhoto,
            hasDepth: asset.mediaSubtypes.contains(.photoDepthEffect),
            isPanorama: asset.mediaSubtypes.contains(.photoPanorama),
            burstID: asset.burstIdentifier,
            isBurstRepresentative: asset.representsBurst,
            hasSecondOriginal: resources.contains { $0.type == .alternatePhoto || $0.type == .audio }
        )
    }

    /// The edited version if there is one (that's what the user sees in Photos), otherwise the original.
    nonisolated static func primaryPhotoResource(in resources: [PHAssetResource]) -> PHAssetResource? {
        resources.first { $0.type == .fullSizePhoto } ?? resources.first { $0.type == .photo }
    }

    /// The user's own albums with what's in them. Shared albums take no space in the library.
    func albums() async -> [(id: String, title: String, itemIDs: [String])] {
        await Task.detached(priority: .utility) {
            var albums: [(id: String, title: String, itemIDs: [String])] = []
            let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
            for index in 0..<collections.count {
                let collection = collections.object(at: index)
                guard collection.assetCollectionSubtype != .albumCloudShared else { continue }
                let assets = PHAsset.fetchAssets(in: collection, options: nil)
                let ids = (0..<assets.count).map { assets.object(at: $0).localIdentifier }
                albums.append((collection.localIdentifier, collection.localizedTitle ?? "", ids))
            }
            return albums
        }.value
    }

    /// A photo in the form the transfer engine moves. Nil when it's gone, or moving it would lose part of it.
    func movablePhoto(for identifier: String) -> VideoAsset? {
        guard let asset = asset(for: identifier), asset.mediaType == .image else { return nil }
        let photo = Self.makePhotoAsset(from: asset)
        return PhotoCategory.move.matches(photo) ? VideoAsset(photo: photo) : nil
    }

    // MARK: Pictures

    /// A small picture for on-device analysis. Never downloads; nil for photos only in iCloud.
    nonisolated static func analysisImage(for identifier: String, side: CGFloat) async -> CGImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        let once = OnceFlag()
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side),
                                                  contentMode: .aspectFit, options: options) { @Sendable image, _ in
                guard once.claim() else { return }
                continuation.resume(returning: image?.cgImage)
            }
        }
    }

    /// The whole picture, large enough for a closer look.
    func preview(for identifier: String) async -> UIImage? {
        guard let asset = asset(for: identifier) else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        let once = OnceFlag()
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 1400, height: 1400),
                                                  contentMode: .aspectFit, options: options) { @Sendable image, _ in
                guard once.claim() else { return }
                continuation.resume(returning: image)
            }
        }
    }

    /// The photo's data as shown in Photos (with edits), from this iPhone only.
    func photoData(for identifier: String) async throws -> Data {
        guard let asset = asset(for: identifier) else { throw PhotoLibraryError.assetNotFound }
        let options = PHImageRequestOptions()
        options.version = .current
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = false
        let once = OnceFlag()
        let data: Data? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { @Sendable data, _, _, _ in
                guard once.claim() else { return }
                continuation.resume(returning: data)
            }
        }
        guard let data else { throw PhotoLibraryError.noPhotoResource }
        return data
    }

    /// Writes a Live Photo's still, exactly as stored, to `directory`.
    func exportStill(for identifier: String, to directory: URL) async throws -> URL {
        guard let asset = asset(for: identifier) else { throw PhotoLibraryError.assetNotFound }
        guard let resource = Self.primaryPhotoResource(in: PHAssetResource.assetResources(for: asset)) else {
            throw PhotoLibraryError.noPhotoResource
        }
        let ext = (resource.originalFilename as NSString).pathExtension
        let destination = directory.appending(path: "still.\(ext.isEmpty ? "heic" : ext)")
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = false
        try await PHAssetResourceManager.default().writeData(for: resource, toFile: destination, options: options)
        return destination
    }

    // MARK: Save

    /// Saves a photo file into Photos. With `original`, the new photo gets its date, place, favorite and
    /// hidden state and albums (those the app may add to). The file is moved. Returns the new asset's ID.
    func savePhoto(fileURL: URL, filename: String, creationDate: Date?, latitude: Double?, longitude: Double?,
                   copying originalID: String? = nil) async throws -> String {
        let status = authorizationStatus
        guard status == .authorized || status == .limited else { throw PhotoLibraryError.notAuthorized }
        let original = originalID.flatMap { asset(for: $0) }
        if originalID != nil && original == nil { throw PhotoLibraryError.assetNotFound }
        var albums: [PHAssetCollection] = []
        if let original {
            PHAssetCollection.fetchAssetCollectionsContaining(original, with: .album, options: nil)
                .enumerateObjects { collection, _, _ in
                    if collection.canPerform(.addContent) { albums.append(collection) }
                }
        }
        let albumsBox = UncheckedSendableBox(albums)
        let isFavorite = original?.isFavorite ?? false
        let isHidden = original?.isHidden ?? false
        let identifier = IdentifierBox()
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
            request.addResource(with: .photo, fileURL: fileURL, options: options)
            guard let placeholder = request.placeholderForCreatedAsset else { return }
            identifier.value = placeholder.localIdentifier
            for album in albumsBox.value {
                PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
            }
        }
        guard let id = identifier.value else { throw PhotoLibraryError.noPhotoResource }
        return id
    }

    /// What these photos and videos take on this iPhone (iCloud-only ones take nothing).
    nonisolated static func localBytes(of identifiers: [String]) async -> Int64 {
        await Task.detached(priority: .userInitiated) {
            let options = PHFetchOptions()
            options.includeHiddenAssets = true
            options.includeAllBurstAssets = true
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: options)
            var bytes: Int64 = 0
            for index in 0..<assets.count {
                for resource in PHAssetResource.assetResources(for: assets.object(at: index))
                where (resource.value(forKey: "locallyAvailable") as? NSNumber)?.boolValue ?? true {
                    bytes += (resource.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0
                }
            }
            return bytes
        }.value
    }
}

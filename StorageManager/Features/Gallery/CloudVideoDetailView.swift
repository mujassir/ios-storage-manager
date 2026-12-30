import SwiftUI
import Combine
import SwiftData
import AVKit
import ImageIO

struct CloudVideoDetailView: View {
    let video: MovedVideo
    @Binding var selectedTab: AppTab

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AccountManager.self) private var accounts
    @Environment(PhotoLibraryService.self) private var photos
    @Environment(RestoreService.self) private var restores
    @Environment(LibraryEntryMerger.self) private var merger
    @Query private var linkedAccounts: [LinkedAccount]

    /// The smaller copy made when this video was moved is still in Photos.
    @State private var hasShrunkCopy = false
    @State private var media: PlayableMedia?
    @State private var player: AVPlayer?
    /// A photo's picture, once downloaded.
    @State private var picture: UIImage?
    @State private var hasStartedPlaying = false
    @State private var isBuffering = false
    @State private var loadError: String?
    @State private var showRestoreOptions = false
    @State private var isUpdatingShare = false
    @State private var shareError: String?
    @State private var showDeleteConfirmation = false
    /// The original is still in the Photos library (checked when the screen opens).
    @State private var isInPhotos = false
    @State private var isDeleting = false
    @State private var deleteError: String?
    @State private var holdToken = UUID()

    private var account: LinkedAccount? {
        linkedAccounts.first { $0.accountKey == video.accountKey }
    }
    private var isConnected: Bool { account.map(accounts.isConnected) ?? false }

    var body: some View {
        List {
            Section {
                // Portrait videos would make the player taller than the screen and push the timeline
                // off the bottom, so the box is at most 4:5 (the video is letterboxed inside it).
                playerArea
                    .aspectRatio(max(aspectRatio, 4 / 5), contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 560)
                    .background(.black)
                    .listRowInsets(EdgeInsets())
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(video.displayTitle).font(.title3.bold())
                    if let date = video.createdAt {
                        Text(date.formatted(date: .complete, time: .shortened)).foregroundStyle(.secondary)
                    }
                }
                if !video.placeName.isEmpty { LabeledContent("Place", value: video.placeName) }
                if !video.isPhoto { LabeledContent("Length", value: DurationFormatting.string(video.durationSeconds)) }
                LabeledContent("Size", value: ByteFormatting.string(video.sizeBytes))
                if video.pixelWidth > 0 { LabeledContent("Resolution", value: "\(video.pixelWidth) × \(video.pixelHeight)") }
            }

            Section("Stored in") {
                LabeledContent(video.provider.displayName, value: account?.email ?? String(localized: "Disconnected account"))
                Text(video.remotePath).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                if hasShrunkCopy {
                    Label("Full quality in \(video.provider.displayName), smaller copy on iPhone", systemImage: "arrow.down.right.and.arrow.up.left")
                        .font(.footnote)
                }
            }

            Section {
                shareControls
            } header: {
                Text("Share")
            } footer: {
                Text(video.shareURL == nil
                     ? "Create a view-only link anyone can open in a browser, without signing in."
                     : video.isPhoto ? "Anyone with this link can see and download the photo."
                     : "Anyone with this link can watch and download the video.")
            }

            // Only offered when the video isn't in Photos anymore (or a restore is in progress or just finished).
            if !isInPhotos || restores.states[video.catalogID] != nil {
                Section {
                    restoreButton
                } footer: {
                    Text(hasShrunkCopy
                         ? "Restoring saves the original file back to Photos at its original date and place, and replaces the smaller copy (iOS asks to confirm deleting it)."
                         : "Restoring saves the original file back to Photos at its original date and place.")
                }
            }

            Section {
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    HStack {
                        Label(video.isPhoto ? "Delete Photo" : "Delete Video", systemImage: "trash")
                        if isDeleting { Spacer(); ProgressView() }
                    }
                }
                .disabled(isDeleting || !isConnected)
                if let deleteError {
                    Text(deleteError).font(.footnote).foregroundStyle(.red)
                }
            } footer: {
                Text(video.isPhoto
                     ? "Deletes the photo from \(video.provider.displayName) and removes it from the Library."
                     : "Deletes the video from \(video.provider.displayName) and removes it from the Library.")
            }
        }
        .navigationTitle(video.createdAt?.formatted(date: .abbreviated, time: .omitted) ?? (video.isPhoto ? String(localized: "Photo") : String(localized: "Video")))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: isConnected) { await loadMedia() }
        .task(id: video.originalAssetIdentifier) {
            let id = video.originalAssetIdentifier
            isInPhotos = !id.isEmpty && photos.asset(for: id) != nil
            let copyID = video.shrunkCopyIdentifier
            hasShrunkCopy = !copyID.isEmpty && photos.asset(for: copyID) != nil
        }
        // The entry on screen isn't merged away under it.
        .onAppear { merger.hold(video.cloudFileKey, token: holdToken) }
        .onDisappear {
            player?.pause()
            merger.release(token: holdToken)
        }
        .alert(video.isPhoto ? "Delete This Photo?" : "Delete This Video?", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) { Task { await deleteVideo() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(deleteWarning)
        }
        .confirmationDialog("Restore to Photos", isPresented: $showRestoreOptions, titleVisibility: .visible) {
            Button("Restore and Keep Cloud Copy") { restore(deleteCloudCopy: false) }
            Button("Restore and Remove from Cloud", role: .destructive) { restore(deleteCloudCopy: true) }
        }
    }

    @ViewBuilder
    private var shareControls: some View {
        if let url = video.shareURL {
            ShareLink(item: url, subject: Text(video.displayTitle)) {
                Label("Share Link", systemImage: "square.and.arrow.up")
            }
            Button(role: .destructive) {
                Task { await removeShareLink() }
            } label: {
                Label("Stop Sharing", systemImage: "xmark.circle")
            }
            .disabled(isUpdatingShare || !isConnected)
        } else {
            Button {
                Task { await createShareLink() }
            } label: {
                HStack {
                    Label("Create Share Link", systemImage: "link")
                    if isUpdatingShare { Spacer(); ProgressView() }
                }
            }
            .disabled(isUpdatingShare || !isConnected)
        }
        if let shareError {
            Text(shareError).font(.footnote).foregroundStyle(.red)
        }
    }

    /// Says whether this is the last copy, and whether the cloud keeps a deleted copy for a while.
    private var deleteWarning: String {
        let phone = video.isPendingCleanup
            ? String(localized: "The copy on your iPhone isn't affected.")
            : String(localized: "It's no longer on your iPhone, so this deletes the only copy Offload knows about.")
        let cloud = switch video.provider {
        case .googleDrive: String(localized: "Google Drive deletes it permanently; it won't be in the trash.")
        case .oneDrive: String(localized: "OneDrive keeps it in its recycle bin for a while.")
        case .dropbox: String(localized: "Dropbox keeps deleted files for a while, so it can be restored on dropbox.com.")
        case .pcloud: String(localized: "pCloud keeps deleted files in its Trash for a while, so it can be restored on pcloud.com.")
        }
        return "\(phone) \(cloud)"
    }

    private func deleteVideo() async {
        guard let provider = accounts.provider(for: video.accountKey) else { return }
        isDeleting = true
        deleteError = nil
        player?.pause()
        do {
            try await provider.delete(video.remoteFile)
        } catch {
            isDeleting = false
            deleteError = error.localizedDescription
            return
        }
        // Leave the screen before removing the catalog entry it shows, then update the cloud's index.json.
        let target = video
        let key = video.accountKey
        let fileKey = video.cloudFileKey
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            // The file is gone, so every entry for it goes.
            let entries = fileKey.map { LibraryEntryMerger.entries(for: $0, in: context) } ?? [target]
            let ids = Set(entries.map(\.catalogID))
            for entry in entries { context.delete(entry) }
            try? context.save()
            try? await accounts.syncManifest(for: key, removing: ids, files: Set(fileKey.map { [$0.remoteFileID] } ?? []), context: context)
        }
    }

    private func createShareLink() async {
        guard let provider = accounts.provider(for: video.accountKey) else { return }
        isUpdatingShare = true
        shareError = nil
        defer { isUpdatingShare = false }
        do {
            let link = try await provider.createShareLink(for: video.remoteFile)
            video.shareURLString = link.url.absoluteString
            video.sharePermissionID = link.permissionID
            try context.save()
        } catch {
            shareError = error.localizedDescription
        }
    }

    private func removeShareLink() async {
        guard let provider = accounts.provider(for: video.accountKey) else { return }
        isUpdatingShare = true
        shareError = nil
        defer { isUpdatingShare = false }
        do {
            try await provider.removeShareLink(permissionID: video.sharePermissionID, for: video.remoteFile)
            video.shareURLString = ""
            video.sharePermissionID = ""
            try context.save()
        } catch {
            shareError = error.localizedDescription
        }
    }

    private var aspectRatio: CGFloat {
        video.pixelWidth > 0 && video.pixelHeight > 0 ? CGFloat(video.pixelWidth) / CGFloat(video.pixelHeight) : 16 / 9
    }

    @ViewBuilder
    private var playerArea: some View {
        if let picture {
            Image(uiImage: picture).resizable().scaledToFit()
        } else if let player {
            PlayerView(player: player)
                .overlay { bufferingOverlay }
                // Show a spinner until the first frame plays, and again whenever playback stalls to buffer.
                .onReceive(player.publisher(for: \.timeControlStatus).receive(on: RunLoop.main)) { status in
                    if status == .playing { hasStartedPlaying = true }
                    isBuffering = status == .waitingToPlayAtSpecifiedRate
                }
                // A stream that can't load fails the item, not the player: show why, with Try Again,
                // instead of a spinner that never ends.
                .onReceive(itemStatus(of: player)) { status in
                    guard status == .failed else { return }
                    loadError = player.currentItem?.error?.localizedDescription ?? String(localized: "This video couldn't be played.")
                    self.player = nil
                    media = nil
                }
        } else {
            ZStack {
                CatalogThumbnail(data: video.thumbnailJPEG)
                Rectangle().fill(.black.opacity(0.35))
                VStack(spacing: 10) {
                    if !isConnected {
                        Text(video.isPhoto ? "Reconnect \(video.provider.displayName) to see it"
                             : "Reconnect \(video.provider.displayName) to play").foregroundStyle(.white)
                        Button("Go to Clouds") { selectedTab = .clouds }
                            .buttonStyle(.glass)
                    } else if let loadError {
                        Text(loadError).foregroundStyle(.white).multilineTextAlignment(.center).padding()
                        Button("Try Again") { Task { await loadMedia() } }.buttonStyle(.glass)
                    } else {
                        ProgressView().tint(.white)
                    }
                }
            }
        }
    }

    private func itemStatus(of player: AVPlayer) -> AnyPublisher<AVPlayerItem.Status, Never> {
        guard let item = player.currentItem else { return Empty().eraseToAnyPublisher() }
        return item.publisher(for: \.status).receive(on: RunLoop.main).eraseToAnyPublisher()
    }

    /// Before the first frame: the thumbnail, dimmed, with a spinner. Later stalls: just the spinner.
    @ViewBuilder
    private var bufferingOverlay: some View {
        if !hasStartedPlaying {
            ZStack {
                CatalogThumbnail(data: video.thumbnailJPEG)
                Rectangle().fill(.black.opacity(0.35))
                ProgressView().tint(.white).controlSize(.large)
            }
            .allowsHitTesting(false)
            .accessibilityLabel("Loading video")
        } else if isBuffering {
            ProgressView()
                .tint(.white)
                .controlSize(.large)
                .padding(14)
                .background(.black.opacity(0.4), in: .circle)
                .allowsHitTesting(false)
                .accessibilityLabel("Buffering")
        }
    }

    @ViewBuilder
    private var restoreButton: some View {
        switch restores.states[video.catalogID] {
        case .downloading:
            Label("Downloading…", systemImage: "arrow.down.circle")
        case .saving:
            Label("Saving to Photos…", systemImage: "photo.badge.arrow.down")
        case .restored:
            Label("Restored to Photos", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed(let message):
            VStack(alignment: .leading) {
                Text(message).font(.footnote).foregroundStyle(.red)
                Button("Try Again") { showRestoreOptions = true }
            }
        case nil:
            Button {
                showRestoreOptions = true
            } label: {
                Label("Restore to Photos", systemImage: "square.and.arrow.down")
            }
            .disabled(!isConnected)
        }
    }

    private func loadMedia() async {
        guard isConnected, player == nil, let provider = accounts.provider(for: video.accountKey) else { return }
        loadError = nil
        if video.isPhoto {
            await loadPicture(from: provider)
            return
        }
        do {
            let media = try await provider.playableMedia(for: video.remoteFile, filename: video.remotePath)
            self.media = media
            let player = AVPlayer(playerItem: AVPlayerItem(asset: media.asset))
            self.player = player
            // Start right away; AVPlayer begins as soon as enough has streamed.
            player.play()
        } catch {
            loadError = error.localizedDescription
        }
    }

    /// Downloads the photo to a temporary file and reads it at screen size.
    private func loadPicture(from provider: CloudProvider) async {
        guard picture == nil else { return }
        let url = FileManager.default.temporaryDirectory.appending(path: "picture-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            try await provider.download(video.remoteFile, to: url)
            picture = await Self.downsampled(url)
            if picture == nil { loadError = String(localized: "This photo couldn't be shown.") }
        } catch {
            loadError = error.localizedDescription
        }
    }

    @concurrent nonisolated private static func downsampled(_ url: URL) async -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2400,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }

    private func restore(deleteCloudCopy: Bool) {
        let target = video
        // Removing the cloud copy deletes this catalog entry, so leave the screen first.
        if deleteCloudCopy {
            player?.pause()
            dismiss()
        }
        Task { await restores.restore([target], deleteCloudCopy: deleteCloudCopy, context: context) }
    }
}

/// AVPlayerViewController for full-screen, AirPlay and Picture in Picture support.
struct PlayerView: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
    }
}

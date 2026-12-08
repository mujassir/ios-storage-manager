import SwiftUI
import AVFoundation
import Observation

/// The part of a video a preview encodes: a few seconds (Settings: 5 or 10) from the middle.
nonisolated enum ShrinkPreviewSegment {
    static func range(durationSeconds: Double, length requested: Double = 10) -> CMTimeRange {
        let duration = max(durationSeconds, 0)
        let length = min(max(requested, 0), duration)
        let start = max(0, duration / 2 - length / 2)
        return CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                           duration: CMTime(seconds: length, preferredTimescale: 600))
    }
}

/// Encodes a short clip with a preset so the user can compare it with the original before shrinking.
@Observable
final class ShrinkPreviewModel {
    enum Phase: Equatable {
        case downloading(Double)
        case encoding(Double)
        case ready
        case failed(String)
    }

    let video: VideoAsset
    var preset: ShrinkPreset
    /// How long the clip is, in seconds.
    let clipSeconds: Int
    private(set) var phase: Phase = .downloading(0)
    /// The original file and the encoded clip, once ready.
    private(set) var sourceURL: URL?
    private(set) var previewURL: URL?
    private(set) var segment = CMTimeRange.zero
    /// About how big the original's clip is (its share of the file) and how big the preview came out.
    private(set) var originalClipBytes: Int64 = 0
    private(set) var previewBytes: Int64 = 0

    /// The whole video's size after shrinking, going by how much this clip shrank. Comparable with the
    /// sheet's estimate, which is for the whole video, unlike the clip's own sizes.
    var projectedBytes: Int64 {
        guard originalClipBytes > 0 else { return 0 }
        let ratio = min(Double(previewBytes) / Double(originalClipBytes), 1)
        return Int64((Double(video.sizeBytes) * ratio).rounded())
    }

    @ObservationIgnored private let photos: PhotoLibraryService
    @ObservationIgnored private let encoder = VideoReencoder()
    @ObservationIgnored private let workDirectory = FileManager.default.temporaryDirectory
        .appending(path: "ShrinkPreview/\(UUID().uuidString)")
    @ObservationIgnored private var task: Task<Void, Never>?

    init(video: VideoAsset, preset: ShrinkPreset, clipSeconds: Int, photos: PhotoLibraryService) {
        self.video = video
        self.preset = preset
        self.clipSeconds = clipSeconds
        self.photos = photos
    }

    /// Encodes the clip with the current preset, exporting the original first if needed.
    func encode() {
        task?.cancel()
        previewURL = nil
        let preset = preset
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let source: URL
                if let sourceURL {
                    source = sourceURL
                } else {
                    phase = .downloading(0)
                    source = try await photos.exportOriginal(video, to: workDirectory.appending(path: "original")) { fraction in
                        Task { @MainActor [weak self] in
                            if case .downloading = self?.phase { self?.phase = .downloading(fraction) }
                        }
                    }
                    sourceURL = source
                }
                try Task.checkCancellation()
                let duration = (try? await AVURLAsset(url: source).load(.duration).seconds) ?? video.durationSeconds
                let segment = ShrinkPreviewSegment.range(durationSeconds: duration.isFinite ? duration : video.durationSeconds,
                                                       length: Double(clipSeconds))
                self.segment = segment
                phase = .encoding(0)
                let destination = workDirectory.appending(path: "preview-\(preset.rawValue)-\(UUID().uuidString).mov")
                let output = try await encoder.reencode(
                    source: source, to: destination, preset: preset, segment: segment, shouldPause: { false }
                ) { [weak self] fraction in
                    if case .encoding = self?.phase { self?.phase = .encoding(fraction) }
                }
                try Task.checkCancellation()
                let sourceBytes = (try? FileHasher.fileSize(of: source)) ?? video.sizeBytes
                originalClipBytes = duration > 0 ? Int64(Double(sourceBytes) * segment.duration.seconds / duration) : sourceBytes
                previewBytes = output.bytes
                previewURL = output.url
                phase = .ready
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled { phase = .failed(error.localizedDescription) }
            }
        }
    }

    /// Stops any encode and deletes the temporary files.
    func close() {
        task?.cancel()
        try? FileManager.default.removeItem(at: workDirectory)
    }
}

/// The original and the shrunk clip together (stacked or side by side, whichever shows them bigger), playing in
/// sync and looping; pinch zooms both alike. The user can switch the arrangement, and turn the screen to
/// landscape and back.
struct ShrinkPreviewView: View {
    @State private var model: ShrinkPreviewModel
    @State private var original = AVPlayer()
    @State private var shrunk = AVPlayer()
    @State private var zoom: CGFloat = 1
    @State private var zoomAtGestureStart: CGFloat = 1
    @State private var zoomAnchor: UnitPoint = .center
    @State private var loopObserver: NSObjectProtocol?
    @State private var isLandscape = false
    /// The space the two clips share, to choose between stacking them and placing them side by side.
    @State private var comparisonSize: CGSize = .zero
    /// The user's choice of stacked (true) or side by side (false); nil picks whichever shows the clips bigger.
    @State private var stackedChoice: Bool?

    init(video: VideoAsset, preset: ShrinkPreset, clipSeconds: Int, photos: PhotoLibraryService) {
        _model = State(initialValue: ShrinkPreviewModel(video: video, preset: preset, clipSeconds: clipSeconds, photos: photos))
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 16) {
            Picker("Quality", selection: $model.preset) {
                ForEach(ShrinkPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            Group {
                if model.phase == .ready {
                    comparison
                } else {
                    ZStack {
                        Color.black
                        status
                    }
                    .clipShape(.rect(cornerRadius: 12))
                }
            }
            .frame(maxHeight: .infinity)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { comparisonSize = $0 }
            .padding(.horizontal)

            VStack(spacing: 4) {
                if model.phase == .ready {
                    Text("Whole video: \(ByteFormatting.string(model.video.sizeBytes)) → about \(ByteFormatting.string(model.projectedBytes))")
                        .font(.headline)
                        .monospacedDigit()
                }
                if !isLandscape {
                    Text(stacksVertically
                         ? "Original on top, \(model.preset.title) below. Pinch to zoom in on both; double-tap to reset."
                         : "Original on the left, \(model.preset.title) on the right. Pinch to zoom in on both; double-tap to reset.")
                        .multilineTextAlignment(.center)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, isLandscape ? 4 : nil)
        }
        .navigationTitle("Preview")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    withAnimation { stackedChoice = !stacksVertically }
                } label: {
                    Label(stacksVertically ? "Side by Side" : "Top and Bottom",
                          systemImage: stacksVertically ? "rectangle.split.2x1" : "rectangle.split.1x2")
                }
                .accessibilityHint(stacksVertically ? "Shows the two clips side by side" : "Shows one clip above the other")
            }
            if OrientationLock.isPhone {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isLandscape.toggle()
                        // A new screen shape: go back to whichever arrangement fits it best.
                        stackedChoice = nil
                        OrientationLock.rotate(toLandscape: isLandscape)
                    } label: {
                        Label(isLandscape ? "Portrait" : "Landscape",
                              systemImage: isLandscape ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate")
                    }
                    .accessibilityHint(isLandscape ? "Turns the preview upright" : "Turns the preview sideways")
                }
            }
        }
        .onAppear { model.encode() }
        .onChange(of: model.preset) { model.encode() }
        .onChange(of: model.previewURL) { _, url in load(url) }
        .onDisappear {
            original.pause()
            shrunk.pause()
            if let loopObserver { NotificationCenter.default.removeObserver(loopObserver) }
            model.close()
            // The rest of Offload is portrait.
            if isLandscape { OrientationLock.rotate(toLandscape: false) }
        }
    }

    /// Progress or an error, while there's nothing to play yet.
    @ViewBuilder private var status: some View {
        switch model.phase {
        case .downloading(let fraction):
            progress(fraction > 0 ? String(localized: "Downloading from iCloud") : String(localized: "Preparing"), fraction: fraction)
        case .encoding(let fraction):
            progress(String(localized: "Shrinking a \(model.clipSeconds)-second clip"), fraction: fraction)
        case .failed(let message):
            Text(message).foregroundStyle(.white).multilineTextAlignment(.center).padding()
        case .ready:
            EmptyView()
        }
    }

    /// Stacked or side by side, whichever shows each clip bigger in the space there is: a landscape video stacks
    /// on an upright screen and sits side by side on a sideways one.
    private var stacksVertically: Bool {
        stackedChoice ?? ShrinkPreviewLayout.stacks(aspectRatio: displayAspectRatio, in: comparisonSize)
    }

    /// The two clips, the same size, zoomed together.
    private var comparison: some View {
        let layout = stacksVertically ? AnyLayout(VStackLayout(spacing: ShrinkPreviewLayout.spacing)) : AnyLayout(HStackLayout(spacing: ShrinkPreviewLayout.spacing))
        return layout {
            pane(original, label: String(localized: "Original"), isOriginal: true)
            pane(shrunk, label: model.preset.title, isOriginal: false)
        }
        // Like a video timeline, the comparison reads left to right in every language, so "on the left" holds.
        .environment(\.layoutDirection, .leftToRight)
        .contentShape(.rect)
        .gesture(
            MagnifyGesture()
                .onChanged { value in
                    if zoomAtGestureStart == zoom && value.magnification != 1 {
                        // The gesture spans both panes: zoom the same spot in each.
                        let x = value.startAnchor.x, y = value.startAnchor.y
                        zoomAnchor = stacksVertically
                            ? UnitPoint(x: x, y: y < 0.5 ? y * 2 : (y - 0.5) * 2)
                            : UnitPoint(x: x < 0.5 ? x * 2 : (x - 0.5) * 2, y: y)
                    }
                    zoom = min(max(zoomAtGestureStart * value.magnification, 1), 5)
                }
                .onEnded { _ in zoomAtGestureStart = zoom }
        )
        .onTapGesture(count: 2) {
            withAnimation { zoom = 1 }
            zoomAtGestureStart = 1
        }
    }

    private func pane(_ player: AVPlayer, label: String, isOriginal: Bool) -> some View {
        PlayerLayerView(player: player)
            .scaleEffect(zoom, anchor: zoomAnchor)
            .aspectRatio(displayAspectRatio, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black)
            .clipShape(.rect(cornerRadius: 12))
            .overlay(alignment: .topLeading) { tag(label).padding(8) }
            .accessibilityElement()
            .accessibilityLabel(isOriginal ? String(localized: "Original video") : String(localized: "Preview with \(label)"))
    }

    private var displayAspectRatio: CGFloat {
        guard model.video.pixelWidth > 0, model.video.pixelHeight > 0 else { return 16 / 9 }
        return CGFloat(model.video.pixelWidth) / CGFloat(model.video.pixelHeight)
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.black.opacity(0.55), in: .capsule)
            .foregroundStyle(.white)
    }

    private func progress(_ title: String, fraction: Double) -> some View {
        VStack(spacing: 12) {
            ProgressView(value: fraction)
                .tint(.white)
                .frame(maxWidth: 200)
            Text(title).foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }

    // MARK: Playback

    private func load(_ previewURL: URL?) {
        original.pause()
        shrunk.pause()
        guard let previewURL, let sourceURL = model.sourceURL else { return }
        let segment = model.segment
        if original.currentItem == nil || (original.currentItem?.asset as? AVURLAsset)?.url != sourceURL {
            let item = AVPlayerItem(url: sourceURL)
            original.replaceCurrentItem(with: item)
        }
        original.currentItem?.forwardPlaybackEndTime = segment.end
        original.isMuted = true
        shrunk.replaceCurrentItem(with: AVPlayerItem(url: previewURL))
        shrunk.isMuted = true
        for player in [original, shrunk] {
            player.automaticallyWaitsToMinimizeStalling = false
            player.actionAtItemEnd = .pause
        }
        if let loopObserver { NotificationCenter.default.removeObserver(loopObserver) }
        loopObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: shrunk.currentItem, queue: .main
        ) { _ in
            Task { @MainActor in playTogether() }
        }
        playTogether()
    }

    /// Starts both clips from the beginning together. Waits until both are ready: starting a player
    /// before its item is ready (or with `setRate(_:time:atHostTime:)`) throws and crashes the app.
    private func playTogether() {
        let segment = model.segment
        Task {
            guard await isReady(original), await isReady(shrunk) else { return }
            original.pause()
            shrunk.pause()
            await original.seek(to: segment.start, toleranceBefore: .zero, toleranceAfter: .zero)
            await shrunk.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            // Both are paused on the exact frame, so starting them back to back keeps them together.
            // (No preroll: after a clip has played to its end it may never report back.)
            original.play()
            shrunk.play()
        }
    }

    /// Waits up to 10 seconds for the player's item to be ready to play.
    private func isReady(_ player: AVPlayer) async -> Bool {
        for _ in 0..<200 {
            guard let item = player.currentItem, item.status != .failed else { return false }
            if item.status == .readyToPlay { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }
}

nonisolated enum ShrinkPreviewLayout {
    static let spacing: CGFloat = 8

    /// Whether two clips of `aspectRatio` (width / height) are bigger stacked than side by side in `size`.
    static func stacks(aspectRatio: CGFloat, in size: CGSize) -> Bool {
        guard size.width > 0, size.height > 0, aspectRatio > 0 else { return aspectRatio >= 1 }
        // Width of a clip fitted into a w × h space.
        func fittedWidth(_ w: CGFloat, _ h: CGFloat) -> CGFloat { min(w, h * aspectRatio) }
        let stacked = fittedWidth(size.width, (size.height - spacing) / 2)
        let sideBySide = fittedWidth((size.width - spacing) / 2, size.height)
        return stacked >= sideBySide
    }
}

/// An `AVPlayerLayer` in SwiftUI (plays HDR as HDR).
private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        view.playerLayer.player = player
    }
}

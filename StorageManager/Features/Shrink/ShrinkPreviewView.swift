import SwiftUI
import AVFoundation
import Observation

/// The part of a video a preview encodes: about 5 seconds from the middle.
nonisolated enum ShrinkPreviewSegment {
    static let length: Double = 5

    static func range(durationSeconds: Double) -> CMTimeRange {
        let duration = max(durationSeconds, 0)
        let length = min(Self.length, duration)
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
    private(set) var phase: Phase = .downloading(0)
    /// The original file and the encoded clip, once ready.
    private(set) var sourceURL: URL?
    private(set) var previewURL: URL?
    private(set) var segment = CMTimeRange.zero
    /// About how big the original's clip is (its share of the file) and how big the preview came out.
    private(set) var originalClipBytes: Int64 = 0
    private(set) var previewBytes: Int64 = 0

    @ObservationIgnored private let photos: PhotoLibraryService
    @ObservationIgnored private let encoder = VideoReencoder()
    @ObservationIgnored private let workDirectory = FileManager.default.temporaryDirectory
        .appending(path: "ShrinkPreview/\(UUID().uuidString)")
    @ObservationIgnored private var task: Task<Void, Never>?

    init(video: VideoAsset, preset: ShrinkPreset, photos: PhotoLibraryService) {
        self.video = video
        self.preset = preset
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
                let segment = ShrinkPreviewSegment.range(durationSeconds: duration.isFinite ? duration : video.durationSeconds)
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

/// Original and shrunk clip, one over the other with a divider to drag, playing in sync and looping.
struct ShrinkPreviewView: View {
    @State private var model: ShrinkPreviewModel
    @State private var original = AVPlayer()
    @State private var shrunk = AVPlayer()
    /// Share of the width showing the original, from the left.
    @State private var divider: CGFloat = 0.5
    @State private var zoom: CGFloat = 1
    @State private var zoomAtGestureStart: CGFloat = 1
    @State private var zoomAnchor: UnitPoint = .center
    @State private var loopObserver: NSObjectProtocol?
    @Environment(\.dismiss) private var dismiss

    init(video: VideoAsset, preset: ShrinkPreset, photos: PhotoLibraryService) {
        _model = State(initialValue: ShrinkPreviewModel(video: video, preset: preset, photos: photos))
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            VStack(spacing: 16) {
                Picker("Quality", selection: $model.preset) {
                    ForEach(ShrinkPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                ZStack {
                    Color.black
                    switch model.phase {
                    case .ready:
                        comparison
                    case .downloading(let fraction):
                        progress(fraction > 0 ? "Downloading from iCloud" : "Preparing", fraction: fraction)
                    case .encoding(let fraction):
                        progress("Shrinking a 5-second clip", fraction: fraction)
                    case .failed(let message):
                        Text(message).foregroundStyle(.white).multilineTextAlignment(.center).padding()
                    }
                }
                .clipShape(.rect(cornerRadius: 12))
                .padding(.horizontal)

                VStack(spacing: 4) {
                    if model.phase == .ready {
                        Text("This clip: \(ByteFormatting.string(model.originalClipBytes)) → \(ByteFormatting.string(model.previewBytes))")
                            .font(.headline)
                            .monospacedDigit()
                    }
                    Text("Drag the divider to compare. Pinch to zoom in on detail.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom)
            }
            .navigationTitle("Preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", role: .confirm) { dismiss() }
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
        }
    }

    private var comparison: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack {
                Group {
                    PlayerLayerView(player: original)
                    PlayerLayerView(player: shrunk)
                        .mask(alignment: .trailing) {
                            Rectangle().frame(width: width * (1 - divider))
                        }
                }
                .scaleEffect(zoom, anchor: zoomAnchor)

                // The divider and its labels stay put while zooming.
                Rectangle()
                    .fill(.white)
                    .frame(width: 2)
                    .shadow(radius: 2)
                    .position(x: width * divider, y: geometry.size.height / 2)
                    .frame(height: geometry.size.height)
                Image(systemName: "arrow.left.and.right.circle.fill")
                    .font(.title)
                    .foregroundStyle(.white, .black.opacity(0.5))
                    .position(x: width * divider, y: geometry.size.height / 2)
                    .accessibilityHidden(true)
                VStack {
                    HStack {
                        tag("Original")
                        Spacer()
                        tag(model.preset.title)
                    }
                    Spacer()
                }
                .padding(8)
            }
            .contentShape(.rect)
            .clipped()
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in divider = min(max(value.location.x / max(width, 1), 0), 1) }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        if zoomAtGestureStart == zoom && value.magnification != 1 { zoomAnchor = value.startAnchor }
                        zoom = min(max(zoomAtGestureStart * value.magnification, 1), 5)
                    }
                    .onEnded { _ in zoomAtGestureStart = zoom }
            )
            .onTapGesture(count: 2) {
                withAnimation { zoom = 1 }
                zoomAtGestureStart = 1
            }
            .accessibilityElement()
            .accessibilityLabel("Original on the left, \(model.preset.title) on the right")
            .accessibilityValue("\(Int(divider * 100)) percent original")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: divider = min(divider + 0.1, 1)
                case .decrement: divider = max(divider - 0.1, 0)
                @unknown default: break
                }
            }
        }
        .aspectRatio(displayAspectRatio, contentMode: .fit)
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

    /// Starts both clips from the beginning at the same moment.
    private func playTogether() {
        let segment = model.segment
        Task {
            await original.seek(to: segment.start, toleranceBefore: .zero, toleranceAfter: .zero)
            await shrunk.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            let start = CMTimeAdd(CMClockGetTime(CMClockGetHostTimeClock()), CMTime(seconds: 0.15, preferredTimescale: 600))
            original.setRate(1, time: segment.start, atHostTime: start)
            shrunk.setRate(1, time: .invalid, atHostTime: start)
        }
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

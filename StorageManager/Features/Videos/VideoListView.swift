import SwiftUI
import SwiftData

struct VideoListView: View {
    @Binding var selectedTab: AppTab

    @Environment(LibraryScanner.self) private var scanner
    @Environment(SceneIndex.self) private var sceneIndex
    @Environment(TransferEngine.self) private var transfers
    @Environment(VideoShrinkService.self) private var shrinker
    @Environment(ShrinkLabels.self) private var shrinkLabels
    @AppStorage("videos.filter") private var filter: VideoFilter = .all
    @AppStorage("videos.sort") private var sort: VideoSort = .largest
    @AppStorage("videos.place") private var place: VideoPlace = .onPhone
    @Query private var movedVideos: [MovedVideo]

    @State private var selection = Set<String>()
    @State private var showMoveSheet = false
    @State private var showProgress = false
    @State private var showShrinkSheet = false
    @State private var showShrinkProgress = false
    @State private var playing: VideoAsset?
    @State private var searchText = ""

    /// Videos waiting to move, moving, or already safe in the cloud are listed in the Library tab instead.
    private var hiddenIDs: Set<String> {
        var ids = Set(movedVideos.filter { $0.isVerified && !$0.originalAssetIdentifier.isEmpty }.map(\.originalAssetIdentifier))
        for job in transfers.jobs where !job.state.isFinished { ids.insert(job.id) }
        // Videos being shrunk can't be moved or picked again until they're done.
        ids.formUnion(shrinker.activeIDs)
        return ids
    }
    private var availableVideos: [VideoAsset] {
        let hidden = hiddenIDs
        return scanner.videos.filter { !hidden.contains($0.id) && place.contains($0) }
    }
    private var visibleVideos: [VideoAsset] {
        let shrunkIDs = shrinkLabels.shrunkIDs
        return sort.sorted(availableVideos.filter { filter.matches($0, shrunkIDs: shrunkIDs) && matchesSearch($0) })
    }

    /// Every word must appear in the video's date ("November 2026", "Nov 12"), file name, kind,
    /// or what's in it ("beach", "water", "kids"), from the on-device scene index.
    private func matchesSearch(_ video: VideoAsset) -> Bool {
        // Little words ("kids playing at the beach") would never match a scene word, so they're ignored.
        let ignored: Set<Substring> = ["a", "an", "the", "at", "in", "on", "of", "with", "and", "to",
                                       "playing", "play", "video", "videos", "my", "some"]
        let typed = searchText.lowercased().split(whereSeparator: \.isWhitespace)
        let words = typed.filter { !ignored.contains($0) }
        guard !typed.isEmpty else { return true }
        guard !words.isEmpty else { return true }
        var haystack = video.filename
        if let date = video.creationDate {
            haystack += " " + date.formatted(date: .long, time: .shortened)
            haystack += " " + date.formatted(date: .abbreviated, time: .omitted)
            haystack += " " + date.formatted(.dateTime.weekday(.wide))
        }
        if video.isScreenRecording { haystack += " screen recording" }
        if video.isFavorite { haystack += " favorite favourite" }
        if !video.isLocallyAvailable { haystack += " icloud" }
        haystack = haystack.lowercased()
        return words.allSatisfy { word in
            haystack.contains(word) || sceneIndex.matches(video.id, word: String(word))
        }
    }
    private var selectedVideos: [VideoAsset] { availableVideos.filter { selection.contains($0.id) } }
    private var selectedBytes: Int64 { selectedVideos.reduce(0) { $0 + $1.sizeBytes } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PlaceSwitcher(selection: $place)
                        .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    filterChips
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Section {
                    if visibleVideos.isEmpty && place == .inICloud && !scanner.isScanning && searchText.isEmpty && filter == .all {
                        ContentUnavailableView(
                            "No Videos Only in iCloud",
                            systemImage: "icloud",
                            description: Text("Videos stored only in iCloud Photos, not on this iPhone, appear here. You can copy them to another cloud without deleting them.")
                        )
                    } else if visibleVideos.isEmpty {
                        ContentUnavailableView(
                            scanner.isScanning ? "Scanning…" : "No Videos",
                            systemImage: "video.slash",
                            description: Text(scanner.isScanning ? "Looking through your library." : searchText.isEmpty ? "Nothing matches this filter." : "No videos match “\(searchText)”.")
                        )
                    }
                    if filter == .shrunk && shrinkLabels.remainingCount > 0 {
                        Label("Still checking \(shrinkLabels.remainingCount) videos. More may appear.",
                              systemImage: "magnifyingglass")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if filter == .shrunk {
                        Text("Copies made by Shrink. Videos only in iCloud are listed once they're on this iPhone.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if !searchText.isEmpty && sceneIndex.remainingCount > 0 {
                        Label("Still looking through \(sceneIndex.remainingCount) videos. More results may appear.",
                              systemImage: "sparkle.magnifyingglass")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(visibleVideos) { video in
                        VideoRow(video: video, isSelected: selection.contains(video.id),
                                 shrunkWith: shrinkLabels.preset(for: video.id)) { playing = video }
                            .contentShape(.rect)
                            .onTapGesture { toggle(video) }
                            .hoverEffect(.highlight)
                            // Reads the file's Shrink label as the row appears (videos on the iPhone only).
                            .task(id: video.id) { await shrinkLabels.check(video) }
                            .contextMenu {
                                Button("Play", systemImage: "play.fill") { playing = video }
                                Button(selection.contains(video.id) ? "Deselect" : "Select",
                                       systemImage: selection.contains(video.id) ? "circle" : "checkmark.circle") { toggle(video) }
                                if let preset = shrinkLabels.preset(for: video.id) {
                                    Text("Shrunk with \(preset.title)")
                                }
                            }
                    }
                } header: {
                    selectAllHeader
                }
            }
            .readableContentWidth()
            .navigationTitle(place == .inICloud ? "In iCloud" : "Phone Videos")
            .searchable(text: $searchText, prompt: "Search “beach”, “dog” or a date")
            .refreshable { await scanner.scan() }
            .task { if scanner.lastScan == nil { await scanner.scan() } }
            .safeAreaInset(edge: .bottom) {
                if !selection.isEmpty {
                    HStack(spacing: 10) {
                        Button {
                            showMoveSheet = true
                        } label: {
                            Label(place == .inICloud
                                  ? "Copy \(selection.count) · \(ByteFormatting.string(selectedBytes))"
                                  : "Move \(selection.count) · \(ByteFormatting.string(selectedBytes))",
                                  systemImage: "icloud.and.arrow.up")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.glassProminent)
                        .keyboardShortcut("m", modifiers: .command)
                        // Shrink works without a cloud account: smaller HEVC copies stay in Photos.
                        Button {
                            showShrinkSheet = true
                        } label: {
                            Label("Shrink", systemImage: "arrow.down.right.and.arrow.up.left")
                                .font(.headline)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.glass)
                        .keyboardShortcut("r", modifiers: .command)
                    }
                    // As wide as the list above it on iPad, not the whole screen.
                    .frame(maxWidth: ReadableContentWidth.maxWidth)
                    .padding()
                } else if shrinker.hasActivity {
                    Button {
                        showShrinkProgress = true
                    } label: {
                        Label(shrinker.isRunning
                              ? "Shrinking \(min(shrinker.finishedCount + 1, shrinker.jobs.count)) of \(shrinker.jobs.count)"
                              : "Shrink finished", systemImage: "arrow.down.right.and.arrow.up.left")
                            .font(.subheadline.weight(.semibold))
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.glass)
                    .padding()
                }
            }
            .sheet(isPresented: $showMoveSheet) {
                MoveSheet(videos: selectedVideos, selectedTab: $selectedTab) {
                    selection.removeAll()
                    showProgress = true
                }
            }
            .sheet(isPresented: $showProgress) {
                TransferProgressView()
            }
            .sheet(isPresented: $showShrinkSheet) {
                ShrinkSheet(videos: selectedVideos, onStartMove: {
                    selection.removeAll()
                    showProgress = true
                }) {
                    selection.removeAll()
                    showShrinkProgress = true
                }
            }
            .sheet(isPresented: $showShrinkProgress) {
                ShrinkProgressView()
            }
            .fullScreenCover(item: $playing) { video in
                LocalVideoPlayerView(video: video)
            }
            // Links and older settings may still name the place as a filter.
            .onChange(of: filter, initial: true) { _, newFilter in
                switch newFilter {
                case .inICloud: place = .inICloud; filter = .all
                case .onPhoneOnly: place = .onPhone; filter = .all
                default: break
                }
            }
            .onChange(of: availableVideos.map(\.id)) { _, ids in
                // Drop selections for videos that are gone or now moving.
                selection.formIntersection(ids)
            }
        }
    }

    private var someVisibleSelected: Bool {
        visibleVideos.contains { selection.contains($0.id) }
    }

    /// "37 videos · 4.43 GB" with a checkbox that selects or deselects every video in the current filter,
    /// and the sort menu at the end.
    private var selectAllHeader: some View {
        HStack(spacing: 12) {
            Button {
                if allVisibleSelected {
                    selection.subtract(visibleVideos.map(\.id))
                } else {
                    selection.formUnion(visibleVideos.map(\.id))
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: allVisibleSelected ? "checkmark.circle.fill"
                          : someVisibleSelected ? "minus.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(someVisibleSelected ? Color.accentColor : Color.secondary)
                    Text("\(visibleVideos.count) videos · \(ByteFormatting.string(visibleVideos.reduce(0) { $0 + $1.sizeBytes }))")
                        .foregroundStyle(Color.secondary)
                    Spacer()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(visibleVideos.isEmpty)
            .keyboardShortcut("a", modifiers: .command)
            .accessibilityLabel(allVisibleSelected ? "Deselect all" : "Select all")
            .accessibilityValue("\(visibleVideos.count) videos")

            Menu {
                Picker("Sort", selection: $sort) {
                    ForEach(VideoSort.allCases) { option in
                        Label(option.title, systemImage: option.systemImage).tag(option)
                    }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.body.weight(.medium))
                    .frame(minWidth: 32, minHeight: 32)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Sort")
            .accessibilityValue(sort.title)
        }
        .textCase(nil)
    }

    private var allVisibleSelected: Bool {
        !visibleVideos.isEmpty && visibleVideos.allSatisfy { selection.contains($0.id) }
    }

    private func toggle(_ video: VideoAsset) {
        if selection.contains(video.id) { selection.remove(video.id) } else { selection.insert(video.id) }
    }

    /// The Shrunk chip appears once there's a shrunk copy (or it's the chosen filter, e.g. from a link).
    private var chipFilters: [VideoFilter] {
        VideoFilter.allCases.filter { option in
            // The switcher above the chips already splits the iPhone from iCloud.
            guard option != .inICloud && option != .onPhoneOnly else { return false }
            return option != .shrunk || filter == .shrunk || count(matching: .shrunk) > 0
        }
    }

    private func count(matching option: VideoFilter) -> Int {
        let shrunkIDs = shrinkLabels.shrunkIDs
        return availableVideos.filter { option.matches($0, shrunkIDs: shrunkIDs) }.count
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer {
                HStack(spacing: 8) {
                    ForEach(chipFilters) { option in
                        Button {
                            filter = option
                        } label: {
                            Text("\(option.title) (\(count(matching: option)))")
                                .font(.subheadline.weight(filter == option ? .semibold : .regular))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(filter == option ? .regular.tint(.accentColor.opacity(0.35)).interactive() : .regular.interactive(), in: .capsule)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 4)
            }
        }
    }
}

private struct VideoRow: View {
    let video: VideoAsset
    let isSelected: Bool
    /// Set when this video is a copy made by Shrink: shows a dot on the thumbnail.
    var shrunkWith: ShrinkPreset?
    let onPlay: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            Button(action: onPlay) {
                AssetThumbnail(identifier: video.id)
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.caption)
                            .foregroundStyle(.white)
                            .padding(7)
                            .background(.black.opacity(0.45), in: .circle)
                    }
                    .overlay(alignment: .topTrailing) {
                        if shrunkWith != nil {
                            ShrunkDot().padding(4)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play")
            VStack(alignment: .leading, spacing: 4) {
                Text(video.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? video.filename)
                    .font(.body)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(DurationFormatting.string(video.durationSeconds))
                    if video.isScreenRecording { Image(systemName: "record.circle").accessibilityLabel("Screen recording") }
                    if video.isFavorite { Image(systemName: "heart.fill").accessibilityLabel("Favorite") }
                    Spacer(minLength: 8)
                    Text(ByteFormatting.string(video.sizeBytes))
                        .monospacedDigit()
                        .fontWeight(.medium)
                        .foregroundStyle(Color.primary)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityValue(shrunkWith.map { "Shrunk with \($0.title)" } ?? "")
        .accessibilityAction(named: "Play", onPlay)
    }
}

/// "On iPhone | In iCloud", drawn to match the search field above it: the same height, width and fill.
/// (A segmented Picker can't be made exactly as tall as the search field.)
private struct PlaceSwitcher: View {
    @Binding var selection: VideoPlace
    @Namespace private var thumb

    /// The search field's height on iOS 26.
    private static let height: CGFloat = 44

    var body: some View {
        HStack(spacing: 0) {
            ForEach(VideoPlace.allCases) { place in
                Button {
                    withAnimation(.snappy(duration: 0.25)) { selection = place }
                } label: {
                    Text(place.title)
                        .font(.body.weight(selection == place ? .semibold : .regular))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if selection == place {
                                Capsule()
                                    .fill(Self.thumbColor)
                                    .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == place ? .isSelected : [])
            }
        }
        .padding(3)
        .frame(height: Self.height)
        .background(Color(.tertiarySystemFill), in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Videos")
    }

    /// White in light mode, like a segmented control's thumb; a lifted gray in dark mode.
    private static let thumbColor = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemGray3 : .white
    })
}

/// The dot on a thumbnail that marks a copy made by Shrink.
struct ShrunkDot: View {
    var body: some View {
        Circle()
            .fill(Color.accentColor)
            .frame(width: 10, height: 10)
            .overlay { Circle().stroke(.white, lineWidth: 1.5) }
            .shadow(color: .black.opacity(0.25), radius: 1)
            .accessibilityHidden(true)
    }
}

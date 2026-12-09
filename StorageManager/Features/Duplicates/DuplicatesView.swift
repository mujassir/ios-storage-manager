import SwiftUI

/// Copies of the same video: review, pick the one to keep, then delete the rest in one go. Exact copies are
/// selected to start with; look-alikes are not, since only the user can tell whether a trimmed or re-saved
/// copy is worth keeping. Deleted videos stay in Recently Deleted for 30 days.
struct DuplicatesView: View {
    @Environment(DuplicateFinder.self) private var finder
    @Environment(LibraryScanner.self) private var scanner
    @Environment(PhotoLibraryService.self) private var photos
    @Environment(ShrinkLabels.self) private var shrinkLabels
    @Environment(VideoShrinkService.self) private var shrinker
    /// Group IDs chosen for deletion. Exact groups start selected (see `seedSelection`).
    @State private var selected: Set<String> = []
    /// Groups whose selection has been set up, so a rescan doesn't re-select what the user cleared.
    @State private var seen: Set<String> = []
    /// Group ID → the video to keep, when the user picked one other than the best.
    @State private var kept: [String: String] = [:]
    @State private var isDeleting = false
    @State private var confirmDelete = false
    @State private var message: String?
    @State private var playing: VideoAsset?

    /// Groups whose videos are all still in the library.
    private var groups: [DuplicateGroup] {
        let ids = Set(scanner.videos.map(\.id))
        return finder.groups.filter { $0.videos.allSatisfy { ids.contains($0.id) } }
    }

    private var exactGroups: [DuplicateGroup] { groups.filter { $0.kind == .exact } }
    private var similarGroups: [DuplicateGroup] { groups.filter { $0.kind == .similar } }
    private var selectedGroups: [DuplicateGroup] { groups.filter { selected.contains($0.id) } }
    private var selectedIDs: [String] { selectedGroups.flatMap { $0.idsToDelete(keeping: keptID(for: $0)) } }
    private var selectedBytes: Int64 { selectedGroups.reduce(0) { $0 + $1.savedBytes(keeping: keptID(for: $1)) } }

    private func keptID(for group: DuplicateGroup) -> String {
        kept[group.id].flatMap { id in group.videos.contains { $0.id == id } ? id : nil } ?? group.best.id
    }

    var body: some View {
        List {
            if finder.isRunning {
                Section { progress }
            }
            if let message {
                Section {
                    Label(message, systemImage: "checkmark.circle").foregroundStyle(.green)
                }
            }
            if groups.isEmpty && !finder.isRunning && message == nil {
                ContentUnavailableView("No Duplicates", systemImage: "checkmark.circle",
                                       description: Text("None of your videos look like copies of each other."))
            }
            if !exactGroups.isEmpty {
                Section {
                    ForEach(exactGroups) { row($0) }
                } header: {
                    Text("Exact copies")
                } footer: {
                    Text("Same length, resolution and content. The copy with the best quality is kept; tap another to keep it instead.")
                }
            }
            if !similarGroups.isEmpty {
                Section {
                    ForEach(similarGroups) { row($0) }
                } header: {
                    Text("Look alike")
                } footer: {
                    Text("Trimmed, re-saved or re-downloaded copies. Tap a thumbnail to play it and check before selecting. Deleted videos stay in Recently Deleted for 30 days.")
                }
            }
        }
        .navigationTitle("Duplicates")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Scan Again", systemImage: "arrow.clockwise") {
                    message = nil
                    finder.run(videos: scanner.videos, excluding: DuplicateFinder.shrunkCopyIDs(labels: shrinkLabels, shrinker: shrinker),
                               userInitiated: true)
                }
                .disabled(finder.isRunning)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !groups.isEmpty {
                Button {
                    confirmDelete = true
                } label: {
                    HStack {
                        Text("Delete \(selectedIDs.count) Videos (Free \(ByteFormatting.string(selectedBytes)))")
                        if isDeleting { ProgressView() }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .disabled(selectedIDs.isEmpty || isDeleting)
                .padding()
            }
        }
        .confirmationDialog("Delete \(selectedIDs.count) videos?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete \(selectedIDs.count) Videos", role: .destructive) {
                Task { await delete() }
            }
        } message: {
            Text("One video of each group is kept. The others stay in Photos › Recently Deleted for 30 days.")
        }
        .fullScreenCover(item: $playing) { LocalVideoPlayerView(video: $0) }
        .onChange(of: finder.groups, initial: true) { seedSelection() }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(finder.isComparing ? String(localized: "Comparing videos…")
                 : String(localized: "Checking video \(finder.current) of \(finder.total)"))
            ProgressView(value: finder.isComparing ? 1 : finder.fractionCompleted)
            Text("Only new or edited videos are read again next time.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    /// Exact groups start selected, look-alikes don't; a group already seen keeps the user's choice.
    private func seedSelection() {
        for group in finder.groups where !seen.contains(group.id) {
            seen.insert(group.id)
            if group.kind == .exact { selected.insert(group.id) }
        }
    }

    /// The group's checkbox and what it frees, then each video with Keep or Delete.
    private func row(_ group: DuplicateGroup) -> some View {
        let keptID = keptID(for: group)
        let isSelected = selected.contains(group.id)
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                if isSelected { selected.remove(group.id) } else { selected.insert(group.id) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(group.videos.count) copies")
                            .foregroundStyle(Color.primary)
                        Text("Free \(ByteFormatting.string(group.savedBytes(keeping: keptID)))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            ForEach(group.videos) { video in
                videoLine(video, in: group, isKept: !isSelected || video.id == keptID)
            }
        }
        .padding(.vertical, 4)
    }

    /// Thumbnail (plays the video), date, resolution, length and size. Tapping the rest keeps this one.
    private func videoLine(_ video: VideoAsset, in group: DuplicateGroup, isKept: Bool) -> some View {
        HStack(spacing: 12) {
            Button {
                playing = video
            } label: {
                AssetThumbnail(identifier: video.id, side: 48)
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.caption)
                            .foregroundStyle(.white)
                            .shadow(radius: 2)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play")

            Button {
                kept[group.id] = video.id
                selected.insert(group.id)
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(video.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? video.filename)
                            .font(.subheadline)
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)
                        // "1920×1080", without digit grouping.
                        Text("\("\(video.pixelWidth)×\(video.pixelHeight)") · \(DurationFormatting.string(video.durationSeconds)) · \(ByteFormatting.string(video.sizeBytes))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    fate(kept: isKept)
                        .font(.caption)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isKept ? "Kept" : "Deleted")
            .accessibilityHint("Keeps this video and deletes the other copies")
        }
        .padding(.leading, 36)
    }

    private func fate(kept: Bool) -> some View {
        Text(kept ? "Keep" : "Delete")
            .fontWeight(.semibold)
            .foregroundStyle(kept ? Color.green : Color.red)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background((kept ? Color.green : Color.red).opacity(0.12), in: .capsule)
    }

    private func delete() async {
        isDeleting = true
        defer { isDeleting = false }
        let ids = selectedIDs
        let bytes = selectedBytes
        do {
            try await photos.deleteVideos(withIdentifiers: ids)
            selected.subtract(selectedGroups.map(\.id))
            message = String(localized: "Deleted \(ids.count) videos, \(ByteFormatting.string(bytes)). Empty Photos › Recently Deleted to free it now.")
            await scanner.scan()
        } catch {
            // The user declined the iOS confirmation; nothing changed.
        }
    }
}

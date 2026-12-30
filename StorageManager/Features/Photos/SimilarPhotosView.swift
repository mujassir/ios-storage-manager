import SwiftUI

/// Shots of the same moment and bursts: keep the best, delete the rest. Nothing is selected to start with,
/// because only the user can tell which smile is the right one.
struct SimilarPhotosView: View {
    @Environment(PhotoAnalyzer.self) private var analyzer
    @Environment(PhotoScanner.self) private var scanner
    @Environment(PhotoLibraryService.self) private var library
    @State private var selected: Set<String> = []
    /// Group ID → photos to keep, when the user changed the suggestion.
    @State private var keptByGroup: [String: Set<String>] = [:]
    @State private var confirmsDelete = false
    @State private var isDeleting = false
    @State private var message: String?

    private func kept(in group: SimilarPhotoGroup) -> Set<String> { keptByGroup[group.id] ?? [group.best.id] }

    var body: some View {
        let groups = analyzer.currentGroups(in: scanner.photos)
        let chosen = groups.filter { selected.contains($0.id) }
        let ids = chosen.flatMap { $0.idsToDelete(keeping: kept(in: $0)) }
        let bytes = chosen.reduce(Int64(0)) { $0 + $1.savedBytes(keeping: kept(in: $1)) }
        List {
            if analyzer.isRunning {
                Section { ProgressView(value: analyzer.fractionCompleted) { Text("Checking photos") } }
            }
            if let message {
                Section { Label(message, systemImage: "checkmark.circle").foregroundStyle(.green) }
            }
            if groups.isEmpty && !analyzer.isRunning {
                ContentUnavailableView("No Similar Photos", systemImage: "checkmark.circle",
                                       description: Text("None of your photos look like shots of the same thing."))
            }
            Section {
                ForEach(groups) { row($0) }
            } footer: {
                if !groups.isEmpty {
                    Text("Tap photos to choose which ones to keep. Touch and hold for a closer look. For a burst, the photo shown in your library is always kept.")
                }
            }
        }
        .navigationTitle("Similar Photos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(selected.isEmpty ? "Select All" : "Deselect All") {
                    selected = selected.isEmpty ? Set(groups.map(\.id)) : []
                }
                .disabled(groups.isEmpty)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !groups.isEmpty {
                Button {
                    confirmsDelete = true
                } label: {
                    HStack {
                        Text("Delete \(ids.count) Photos (Free \(ByteFormatting.string(bytes)))")
                        if isDeleting { ProgressView() }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .disabled(ids.isEmpty || isDeleting)
                .padding()
            }
        }
        .confirmationDialog("Delete \(ids.count) photos?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete \(ids.count) Photos", role: .destructive) {
                Task { await delete(ids, bytes: bytes) }
            }
        } message: {
            Text("They stay in Photos › Recently Deleted for 30 days. With iCloud Photos on, they're deleted from your other devices too.")
        }
    }

    private func row(_ group: SimilarPhotoGroup) -> some View {
        let keptIDs = kept(in: group)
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
                        Text(group.isBurst ? String(localized: "Burst of \(group.photos.count) photos")
                             : String(localized: "\(group.photos.count) similar photos"))
                            .foregroundStyle(Color.primary)
                        HStack(spacing: 4) {
                            if let date = group.best.creationDate { Text(date.formatted(date: .abbreviated, time: .shortened)) }
                            Text("·").accessibilityHidden(true)
                            Text("Free \(ByteFormatting.string(group.savedBytes(keeping: keptIDs)))")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(group.photos) { photo in
                        thumbnail(photo, in: group, isKept: keptIDs.contains(photo.id), isSelected: isSelected)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(.vertical, 4)
    }

    private func thumbnail(_ photo: PhotoAsset, in group: SimilarPhotoGroup, isKept: Bool, isSelected: Bool) -> some View {
        Button {
            toggle(photo, in: group)
        } label: {
            AssetThumbnail(identifier: photo.id, side: 96)
                .overlay(alignment: .bottomTrailing) {
                    Text(isKept ? "Keep" : "Delete")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(isKept ? Color.green : Color.red, in: .capsule)
                        .padding(4)
                        .opacity(isKept || isSelected ? 1 : 0.5)
                }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(isKept ? "Mark for Deletion" : "Keep This Photo", systemImage: isKept ? "trash" : "checkmark.circle") {
                toggle(photo, in: group)
            }
        } preview: {
            MediaPreview(identifier: photo.id)
        }
        .accessibilityValue(isKept ? "Kept" : "Deleted")
    }

    /// Switches a photo between keep and delete. At least one is always kept, and a burst keeps the one shown.
    private func toggle(_ photo: PhotoAsset, in group: SimilarPhotoGroup) {
        var ids = kept(in: group)
        if ids.contains(photo.id) {
            guard ids.count > 1, !(group.isBurst && photo.id == group.best.id) else { return }
            ids.remove(photo.id)
        } else {
            ids.insert(photo.id)
        }
        keptByGroup[group.id] = ids
        selected.insert(group.id)
    }

    private func delete(_ ids: [String], bytes: Int64) async {
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await library.deleteAssets(withIdentifiers: ids)
            selected = []
            message = String(localized: "Deleted \(ids.count) photos, \(ByteFormatting.string(bytes)). Empty Photos › Recently Deleted to free it now.")
            await scanner.scan()
        } catch {
            // The user declined the iOS confirmation; nothing changed.
        }
    }
}

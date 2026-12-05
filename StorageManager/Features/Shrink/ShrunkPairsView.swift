import SwiftUI

/// Originals kept next to their shrunk copies: review, then delete the originals in one go.
/// The copy is never suggested for deletion; the user can pick it for a pair from its menu.
struct ShrunkPairsView: View {
    let pairs: [ShrunkPair]
    let onDeleted: () async -> Void

    @Environment(PhotoLibraryService.self) private var photos
    @State private var selected: Set<String>
    @State private var isDeleting = false
    @State private var message: String?
    @State private var copyToDelete: ShrunkPair?

    init(pairs: [ShrunkPair], onDeleted: @escaping () async -> Void) {
        self.pairs = pairs
        self.onDeleted = onDeleted
        _selected = State(initialValue: Set(pairs.map(\.id)))
    }

    private var selectedPairs: [ShrunkPair] { pairs.filter { selected.contains($0.id) } }
    private var selectedBytes: Int64 { selectedPairs.reduce(0) { $0 + $1.savedBytes } }

    var body: some View {
        List {
            if let message {
                Section {
                    Label(message, systemImage: "checkmark.circle").foregroundStyle(.green)
                }
            }
            Section {
                ForEach(pairs) { pair in
                    row(pair)
                }
            } header: {
                Text("Shrunk copy and its original")
            } footer: {
                Text("Each original has the same date, length and place as a smaller copy Offload made. Deleted originals stay in Recently Deleted for 30 days.")
            }
        }
        .navigationTitle("Originals with Copies")
        .safeAreaInset(edge: .bottom) {
            if !pairs.isEmpty && message == nil {
                Button {
                    Task { await deleteOriginals(selectedPairs) }
                } label: {
                    HStack {
                        Text("Delete \(selectedPairs.count) Original\(selectedPairs.count == 1 ? "" : "s") (Free \(ByteFormatting.string(selectedBytes)))")
                        if isDeleting { ProgressView() }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .disabled(selectedPairs.isEmpty || isDeleting)
                .padding()
            }
        }
        .confirmationDialog("Delete the smaller copy?", isPresented: copyDialogBinding, titleVisibility: .visible,
                            presenting: copyToDelete) { pair in
            Button("Delete Copy", role: .destructive) { Task { await deleteCopy(pair) } }
        } message: { _ in
            Text("The original stays and keeps using its full space.")
        }
    }

    private var copyDialogBinding: Binding<Bool> {
        Binding(get: { copyToDelete != nil }, set: { if !$0 { copyToDelete = nil } })
    }

    private func row(_ pair: ShrunkPair) -> some View {
        Button {
            if selected.contains(pair.id) { selected.remove(pair.id) } else { selected.insert(pair.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected.contains(pair.id) ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected.contains(pair.id) ? Color.accentColor : Color.secondary)
                AssetThumbnail(identifier: pair.original.id, side: 44)
                Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                AssetThumbnail(identifier: pair.copy.id, side: 44)
                    .overlay(alignment: .topTrailing) { ShrunkDot().padding(3) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(pair.original.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? pair.original.filename)
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Text("\(ByteFormatting.string(pair.original.sizeBytes)) → \(ByteFormatting.string(pair.copy.sizeBytes)) · \(pair.preset.title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Text("Delete original, free \(ByteFormatting.string(pair.savedBytes))")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityAddTraits(selected.contains(pair.id) ? .isSelected : [])
        .contextMenu {
            Button("Delete the Copy Instead", systemImage: "trash", role: .destructive) { copyToDelete = pair }
        }
    }

    private func deleteOriginals(_ chosen: [ShrunkPair]) async {
        isDeleting = true
        defer { isDeleting = false }
        let bytes = chosen.reduce(0) { $0 + $1.savedBytes }
        do {
            try await photos.deleteVideos(withIdentifiers: chosen.map(\.original.id))
            message = "Deleted \(chosen.count) original\(chosen.count == 1 ? "" : "s"), \(ByteFormatting.string(bytes)). Empty Photos › Recently Deleted to free it now."
            await onDeleted()
        } catch {
            // The user declined the iOS confirmation; nothing changed.
        }
    }

    private func deleteCopy(_ pair: ShrunkPair) async {
        do {
            try await photos.deleteVideos(withIdentifiers: [pair.copy.id])
            selected.remove(pair.id)
            await onDeleted()
        } catch {}
    }
}

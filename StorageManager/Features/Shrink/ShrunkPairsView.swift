import SwiftUI

/// Originals kept next to their shrunk copies: review, then delete the originals in one go. When an original
/// has more than one copy (say High Quality and Smaller), one copy is kept and the others go too; the user
/// picks which from the row's menu. The copies are never all suggested for deletion; the user can choose
/// that for a row from its menu.
struct ShrunkPairsView: View {
    let pairs: [ShrunkPair]
    let onDeleted: () async -> Void

    @Environment(PhotoLibraryService.self) private var photos
    @State private var selected: Set<String>
    /// Original ID → the copy to keep, when the user picked one other than the default.
    @State private var kept: [String: String] = [:]
    @State private var isDeleting = false
    @State private var message: String?
    @State private var copiesToDelete: ShrunkPair?

    init(pairs: [ShrunkPair], onDeleted: @escaping () async -> Void) {
        self.pairs = pairs
        self.onDeleted = onDeleted
        _selected = State(initialValue: Set(pairs.map(\.id)))
    }

    private var selectedPairs: [ShrunkPair] { pairs.filter { selected.contains($0.id) } }
    private var selectedBytes: Int64 { selectedPairs.reduce(0) { $0 + $1.savedBytes(keeping: keptID(for: $1)) } }

    private func keptID(for pair: ShrunkPair) -> String {
        kept[pair.id].flatMap { id in pair.copies.contains { $0.id == id } ? id : nil } ?? pair.defaultKept.id
    }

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
                Text("Original and its smaller copies")
            } footer: {
                Text("Each original has the same date, length and place as a smaller copy Offload made. When there's more than one copy, the High Quality one is kept; touch and hold to keep another. Deleted videos stay in Recently Deleted for 30 days.")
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
        .confirmationDialog(copiesDialogTitle, isPresented: copiesDialogBinding, titleVisibility: .visible,
                            presenting: copiesToDelete) { pair in
            Button(pair.copies.count == 1 ? "Delete Copy" : "Delete \(pair.copies.count) Copies", role: .destructive) {
                Task { await deleteCopies(pair) }
            }
        } message: { _ in
            Text("The original stays and keeps using its full space.")
        }
    }

    private var copiesDialogTitle: String {
        (copiesToDelete?.copies.count ?? 1) == 1 ? "Delete the smaller copy?" : "Delete the smaller copies?"
    }

    private var copiesDialogBinding: Binding<Bool> {
        Binding(get: { copiesToDelete != nil }, set: { if !$0 { copiesToDelete = nil } })
    }

    private func row(_ pair: ShrunkPair) -> some View {
        let keptID = keptID(for: pair)
        let keptCopy = pair.copies.first { $0.id == keptID } ?? pair.defaultKept
        let extras = pair.extraCopies(keeping: keptID)
        return Button {
            if selected.contains(pair.id) { selected.remove(pair.id) } else { selected.insert(pair.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected.contains(pair.id) ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected.contains(pair.id) ? Color.accentColor : Color.secondary)
                AssetThumbnail(identifier: pair.original.id, side: 44)
                Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                AssetThumbnail(identifier: keptCopy.id, side: 44)
                    .overlay(alignment: .topTrailing) { ShrunkDot().padding(3) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(pair.original.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? pair.original.filename)
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Text("\(ByteFormatting.string(pair.original.sizeBytes)) → \(ByteFormatting.string(keptCopy.video.sizeBytes)) · keeps \(keptCopy.preset.title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if !extras.isEmpty {
                        Text("Also deletes the \(extras.map { "\($0.preset.title) copy (\(ByteFormatting.string($0.video.sizeBytes)))" }.formatted(.list(type: .and)))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text("Free \(ByteFormatting.string(pair.savedBytes(keeping: keptID)))")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityAddTraits(selected.contains(pair.id) ? .isSelected : [])
        .contextMenu {
            if pair.copies.count > 1 {
                Picker("Copy to Keep", selection: Binding(get: { keptID }, set: { kept[pair.id] = $0 })) {
                    ForEach(pair.copies) { copy in
                        Text("Keep \(copy.preset.title) (\(ByteFormatting.string(copy.video.sizeBytes)))").tag(copy.id)
                    }
                }
            }
            Button(pair.copies.count == 1 ? "Delete the Copy Instead" : "Delete the Copies Instead",
                   systemImage: "trash", role: .destructive) { copiesToDelete = pair }
        }
    }

    private func deleteOriginals(_ chosen: [ShrunkPair]) async {
        isDeleting = true
        defer { isDeleting = false }
        let bytes = chosen.reduce(0) { $0 + $1.savedBytes(keeping: keptID(for: $1)) }
        let ids = chosen.flatMap { $0.idsToDelete(keeping: keptID(for: $0)) }
        let extraCount = ids.count - chosen.count
        do {
            try await photos.deleteVideos(withIdentifiers: ids)
            var text = "Deleted \(chosen.count) original\(chosen.count == 1 ? "" : "s")"
            if extraCount > 0 { text += " and \(extraCount) extra cop\(extraCount == 1 ? "y" : "ies")" }
            message = text + ", \(ByteFormatting.string(bytes)). Empty Photos › Recently Deleted to free it now."
            await onDeleted()
        } catch {
            // The user declined the iOS confirmation; nothing changed.
        }
    }

    private func deleteCopies(_ pair: ShrunkPair) async {
        do {
            try await photos.deleteVideos(withIdentifiers: pair.copies.map(\.id))
            selected.remove(pair.id)
            await onDeleted()
        } catch {}
    }
}

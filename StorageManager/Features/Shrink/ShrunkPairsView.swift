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
                Text("Each original has the same date, length and place as a smaller copy Offload made. When there's more than one copy, the High Quality one is kept; tap another copy to keep it instead. Deleted videos stay in Recently Deleted for 30 days.")
            }
        }
        .navigationTitle("Originals with Copies")
        .safeAreaInset(edge: .bottom) {
            if !pairs.isEmpty && message == nil {
                Button {
                    Task { await deleteOriginals(selectedPairs) }
                } label: {
                    HStack {
                        Text(deleteButtonTitle)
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
            Button("Delete \(pair.copies.count) Copies", role: .destructive) {
                Task { await deleteCopies(pair) }
            }
        } message: { _ in
            Text("The original stays and keeps using its full space.")
        }
    }

    /// "Delete 2 Originals (Free 1.2 GB)", or "Delete 1 Original + 1 Copy (Free 108 MB)" when extra copies go too.
    private var deleteButtonTitle: String {
        let originals = selectedPairs.count
        let extras = selectedPairs.reduce(0) { $0 + $1.extraCopies(keeping: keptID(for: $1)).count }
        let size = ByteFormatting.string(selectedBytes)
        if extras > 0 {
            return String(localized: "Delete \(originals) Originals + \(extras) Copies (Free \(size))")
        }
        return String(localized: "Delete \(originals) Originals (Free \(size))")
    }

    private var copiesDialogTitle: String {
        (copiesToDelete?.copies.count ?? 1) == 1
            ? String(localized: "Delete the smaller copy?") : String(localized: "Delete the smaller copies?")
    }

    private var copiesDialogBinding: Binding<Bool> {
        Binding(get: { copiesToDelete != nil }, set: { if !$0 { copiesToDelete = nil } })
    }

    /// The original, then every copy made from it, each with its size and whether it's kept or deleted.
    /// Tapping the original's line selects the row; tapping a copy (when there's more than one) keeps it.
    private func row(_ pair: ShrunkPair) -> some View {
        let keptID = keptID(for: pair)
        let isSelected = selected.contains(pair.id)
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                if isSelected { selected.remove(pair.id) } else { selected.insert(pair.id) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    AssetThumbnail(identifier: pair.original.id, side: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pair.original.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? pair.original.filename)
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Text("Original · \(ByteFormatting.string(pair.original.sizeBytes))")
                                .monospacedDigit()
                            fate(kept: !isSelected)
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

            ForEach(pair.copies) { copy in
                copyLine(copy, in: pair, isKept: !isSelected || copy.id == keptID)
            }

            if isSelected {
                Text("Free \(ByteFormatting.string(pair.savedBytes(keeping: keptID)))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
                    .padding(.leading, 36)
            }
        }
        .padding(.vertical, 4)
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

    /// One copy under its original: thumbnail, quality and size. With several copies, tapping one keeps it.
    private func copyLine(_ copy: ShrunkPair.Copy, in pair: ShrunkPair, isKept: Bool) -> some View {
        Button {
            kept[pair.id] = copy.id
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.turn.down.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                AssetThumbnail(identifier: copy.id, side: 36)
                    .overlay(alignment: .topTrailing) { ShrunkDot().padding(2) }
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(copy.preset.title) copy")
                        .font(.subheadline)
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Text(ByteFormatting.string(copy.video.sizeBytes))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                fate(kept: isKept)
                    .font(.caption)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(pair.copies.count < 2 || !selected.contains(pair.id))
        .accessibilityLabel("\(copy.preset.title) copy, \(ByteFormatting.string(copy.video.sizeBytes))")
        .accessibilityValue(isKept ? "Kept" : "Deleted")
        .accessibilityHint(pair.copies.count > 1 ? "Keeps this copy and deletes the others" : "")
    }

    /// "Keep" or "Delete", for the original and each copy.
    private func fate(kept: Bool) -> some View {
        Text(kept ? "Keep" : "Delete")
            .fontWeight(.semibold)
            .foregroundStyle(kept ? Color.green : Color.red)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background((kept ? Color.green : Color.red).opacity(0.12), in: .capsule)
    }

    private func deleteOriginals(_ chosen: [ShrunkPair]) async {
        isDeleting = true
        defer { isDeleting = false }
        let bytes = chosen.reduce(0) { $0 + $1.savedBytes(keeping: keptID(for: $1)) }
        let ids = chosen.flatMap { $0.idsToDelete(keeping: keptID(for: $0)) }
        let extraCount = ids.count - chosen.count
        do {
            try await photos.deleteVideos(withIdentifiers: ids)
            let size = ByteFormatting.string(bytes)
            message = extraCount > 0
                ? String(localized: "Deleted \(chosen.count) originals and \(extraCount) extra copies, \(size). Empty Photos › Recently Deleted to free it now.")
                : String(localized: "Deleted \(chosen.count) originals, \(size). Empty Photos › Recently Deleted to free it now.")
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

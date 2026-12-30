import SwiftUI

/// Finds large, old and duplicate files in a folder the user picks, such as Downloads.
struct FolderCleanupView: View {
    @State private var cleaner = FolderCleaner()
    @State private var isPicking = false
    @State private var selection: Set<URL> = []
    @State private var confirmsDelete = false
    @State private var isDeleting = false
    @State private var message: String?

    var body: some View {
        let result = cleaner.result
        let listed = result.map { $0.duplicates.flatMap(\.files) + $0.large + $0.old } ?? []
        let selected = Self.unique(listed.filter { selection.contains($0.url) })
        let bytes = selected.reduce(Int64(0)) { $0 + $1.bytes }
        List {
            Section {
                Button {
                    isPicking = true
                } label: {
                    Label(cleaner.folder == nil ? String(localized: "Choose a Folder") : String(localized: "Choose Another Folder"),
                          systemImage: "folder")
                }
                if let folder = cleaner.folder { LabeledContent("Folder", value: folder.lastPathComponent) }
                if let result {
                    LabeledContent("Files", value: "\(result.fileCount.formatted()) · \(ByteFormatting.string(result.totalBytes))")
                }
            } footer: {
                Text("Offload can only look in folders you choose. Pick Downloads, or any folder in On My iPhone or iCloud Drive. Files that are only in iCloud aren't downloaded or listed.")
            }
            if cleaner.isScanning {
                Section {
                    if cleaner.total > 0 {
                        ProgressView(value: Double(cleaner.compared), total: Double(cleaner.total)) { Text("Comparing files…") }
                    } else {
                        ProgressView("Reading the folder…")
                    }
                }
            }
            if let message { Section { Text(message) } }
            if let error = cleaner.errorMessage { Section { Text(error).foregroundStyle(.red) } }
            if let result, !cleaner.isScanning { sections(result) }
        }
        .readableContentWidth()
        .navigationTitle("Clean Up Files")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if !listed.isEmpty {
                Button {
                    confirmsDelete = true
                } label: {
                    HStack {
                        Text("Delete \(selected.count) Files (Free \(ByteFormatting.string(bytes)))")
                        if isDeleting { ProgressView() }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .disabled(selected.isEmpty || isDeleting || cleaner.isScanning)
                .padding()
            }
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.folder]) { outcome in
            guard case .success(let url) = outcome else { return }
            selection = []
            message = nil
            cleaner.open(url)
        }
        .confirmationDialog("Delete \(selected.count) files for good?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete \(selected.count) Files", role: .destructive) { Task { await delete(selected) } }
        } message: {
            Text("This can't be undone. Files in iCloud Drive are deleted from your other devices too.")
        }
        .onDisappear { cleaner.close() }
    }

    @ViewBuilder
    private func sections(_ result: FolderScanResult) -> some View {
        if result.duplicates.isEmpty && result.large.isEmpty && result.old.isEmpty {
            ContentUnavailableView("Nothing to Clean Up", systemImage: "checkmark.circle",
                                   description: Text("No duplicate, large or old files in this folder."))
        }
        if !result.duplicates.isEmpty {
            Section {
                Button("Select Extra Copies") { selection.formUnion(result.duplicates.flatMap(\.extras).map(\.url)) }
                ForEach(result.duplicates) { group in
                    ForEach(group.files) { file in
                        // The kept copy can't be selected, so one always stays.
                        fileRow(file, isKept: file.url == group.kept.url)
                    }
                }
            } header: {
                Text("Duplicate Files")
            } footer: {
                Text("Files with exactly the same content. The oldest is kept.")
            }
        }
        if !result.large.isEmpty {
            Section("Over 100 MB") { ForEach(result.large.filter { !isKeptCopy($0, in: result) }) { fileRow($0) } }
        }
        if !result.old.isEmpty {
            Section("Not Changed in a Year") { ForEach(result.old.filter { !isKeptCopy($0, in: result) }) { fileRow($0) } }
        }
    }

    private func isKeptCopy(_ file: FoundFile, in result: FolderScanResult) -> Bool {
        result.duplicates.contains { $0.kept.url == file.url }
    }

    private func fileRow(_ file: FoundFile, isKept: Bool = false) -> some View {
        Button {
            if selection.contains(file.url) { selection.remove(file.url) } else { selection.insert(file.url) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isKept ? "lock.circle" : selection.contains(file.url) ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selection.contains(file.url) ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(file.name).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.primary)
                    Text(isKept ? String(localized: "Keep") : file.modified?.formatted(date: .abbreviated, time: .omitted) ?? file.relativePath)
                        .font(.caption).foregroundStyle(Color.secondary)
                }
                Spacer(minLength: 8)
                Text(ByteFormatting.string(file.bytes)).font(.subheadline).monospacedDigit().foregroundStyle(Color.secondary)
            }
            .contentShape(.rect)
        }
        .disabled(isKept)
        .accessibilityAddTraits(selection.contains(file.url) ? .isSelected : [])
    }

    private static func unique(_ files: [FoundFile]) -> [FoundFile] {
        var seen: Set<URL> = []
        return files.filter { seen.insert($0.url).inserted }
    }

    private func delete(_ files: [FoundFile]) async {
        isDeleting = true
        defer { isDeleting = false }
        let outcome = await cleaner.delete(files)
        selection = []
        var text = String(localized: "Deleted \(outcome.deleted) files, \(ByteFormatting.string(outcome.bytes)).")
        if outcome.failed > 0 { text += " " + String(localized: "\(outcome.failed) files couldn't be deleted.") }
        message = text
    }
}

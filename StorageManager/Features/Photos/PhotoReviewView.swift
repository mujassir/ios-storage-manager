import SwiftUI

/// One kind of photo to clean up: pick some, then delete, shrink, drop the motion or move them.
struct PhotoReviewView: View {
    enum Age: String, CaseIterable, Identifiable {
        case any, month, year
        var id: String { rawValue }

        var title: String {
            switch self {
            case .any: String(localized: "Any Age")
            case .month: String(localized: "Over 30 Days")
            case .year: String(localized: "Over 1 Year")
            }
        }

        var days: Int? {
            switch self {
            case .any: nil
            case .month: 30
            case .year: 365
            }
        }
    }

    enum Order: String, CaseIterable, Identifiable {
        case largest, newest, oldest
        var id: String { rawValue }

        var title: String {
            switch self {
            case .largest: String(localized: "Largest First")
            case .newest: String(localized: "Newest First")
            case .oldest: String(localized: "Oldest First")
            }
        }
    }

    let category: PhotoCategory
    @Binding var selectedTab: AppTab

    @Environment(PhotoLibraryService.self) private var library
    @Environment(PhotoScanner.self) private var scanner
    @Environment(PhotoAnalyzer.self) private var analyzer
    @Environment(PhotoCopyService.self) private var copies
    @Environment(StorageSummaries.self) private var summaries

    /// The category's photos, filtered when the scan changes rather than on every redraw.
    @State private var photos: [PhotoAsset] = []
    @State private var selection: Set<String> = []
    @State private var age: Age
    @State private var order: Order
    @State private var preset: PhotoShrinkPreset = .highQuality
    @State private var isDeleting = false
    @State private var confirmsAction = false
    @State private var message: String?
    @State private var moving: MoveRequest?
    @State private var showsMoveProgress = false

    private struct MoveRequest: Identifiable {
        let id = UUID()
        let videos: [VideoAsset]
    }

    init(category: PhotoCategory, selectedTab: Binding<AppTab>) {
        self.category = category
        _selectedTab = selectedTab
        _age = State(initialValue: category == .screenshots ? .month : .any)
        _order = State(initialValue: category == .screenshots ? .oldest : .largest)
    }

    private var shown: [PhotoAsset] {
        let kept = age.days.map { days in photos.filter { $0.isOlder(thanDays: days) } } ?? photos
        return kept.sorted { a, b in
            switch order {
            case .largest: (category.savedBytes(a), a.id) > (category.savedBytes(b), b.id)
            case .newest: (a.creationDate ?? .distantPast, a.id) > (b.creationDate ?? .distantPast, b.id)
            case .oldest: (a.creationDate ?? .distantFuture, a.id) < (b.creationDate ?? .distantFuture, b.id)
            }
        }
    }

    private func savedBytes(_ photos: [PhotoAsset]) -> Int64 {
        photos.reduce(0) { total, photo in
            total + (category == .shrinkable ? PhotoShrinkEstimate(photo: photo, preset: preset).savedBytes : category.savedBytes(photo))
        }
    }

    var body: some View {
        let shown = shown
        let selected = shown.filter { selection.contains($0.id) }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(category.explanation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let message {
                    Label(message, systemImage: "checkmark.circle").font(.subheadline).foregroundStyle(.green)
                }
                if let summary = copies.summary { summaryView(summary) }
                if category == .shrinkable {
                    Picker("Quality", selection: $preset) {
                        ForEach(PhotoShrinkPreset.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Text("\(shown.count) photos · \(ByteFormatting.string(savedBytes(shown)))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)
            .padding(.bottom, 8)

            if shown.isEmpty {
                ContentUnavailableView("Nothing Here", systemImage: "checkmark.circle",
                                       description: Text("No photos match right now."))
            }
            MediaGrid(items: shown.map { MediaItem($0) }, selection: $selection)
        }
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Age", selection: $age) { ForEach(Age.allCases) { Text($0.title).tag($0) } }
                    Picker("Sort", selection: $order) { ForEach(Order.allCases) { Text($0.title).tag($0) } }
                } label: {
                    Label("Filter", systemImage: "line.3.horizontal.decrease")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(selected.count == shown.count && !shown.isEmpty ? "Deselect All" : "Select All") {
                    selection = selected.count == shown.count ? [] : Set(shown.map(\.id))
                }
                .disabled(shown.isEmpty)
            }
        }
        .safeAreaInset(edge: .bottom) { actionBar(selected) }
        .confirmationDialog(confirmTitle(selected), isPresented: $confirmsAction, titleVisibility: .visible) {
            Button(actionTitle(selected), role: category == .shrinkable ? nil : .destructive) { act(on: selected) }
        } message: {
            Text(confirmMessage)
        }
        .sheet(item: $moving) { request in
            MoveSheet(videos: request.videos, selectedTab: $selectedTab) {
                selection = []
                showsMoveProgress = true
            }
        }
        .sheet(isPresented: $showsMoveProgress) { TransferProgressView() }
        .task(id: summaries.revision) { await filter() }
        .onDisappear { copies.dismissSummary() }
    }

    private func filter() async {
        let category = category, all = scanner.photos, analyses = analyzer.analyses
        let copyIDs = copies.copyIDs, inCloud = summaries.inCloud
        photos = await Task.detached(priority: .userInitiated) {
            all.filter {
                category.matches($0, analysis: analyses[$0.id], copies: copyIDs)
                    && !(category == .move && inCloud.contains($0.id))
            }
        }.value
        selection.formIntersection(photos.map(\.id))
    }

    // MARK: Action

    @ViewBuilder
    private func actionBar(_ selected: [PhotoAsset]) -> some View {
        if copies.isRunning {
            VStack(spacing: 8) {
                ProgressView(value: copies.fractionCompleted) {
                    Text("Photo \(min(copies.processed + 1, copies.total)) of \(copies.total)")
                }
                Button("Stop", role: .cancel) { copies.cancel() }
            }
            .padding()
            .background(.bar)
        } else if !photos.isEmpty {
            VStack(spacing: 8) {
                Button {
                    if category == .move { move(selected) } else { confirmsAction = true }
                } label: {
                    HStack {
                        Text(actionTitle(selected))
                        if isDeleting { ProgressView() }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .disabled(selected.isEmpty || isDeleting)
                if [.screenshots, .saved, .documents].contains(category) {
                    Button("Move to Cloud Instead") { move(selected) }
                        .buttonStyle(.glass)
                        .disabled(selected.filter { PhotoCategory.move.matches($0) }.isEmpty || isDeleting)
                }
            }
            .padding()
        }
    }

    private func actionTitle(_ selected: [PhotoAsset]) -> String {
        let count = selected.count, size = ByteFormatting.string(savedBytes(selected))
        return switch category {
        case .live: String(localized: "Keep \(count) Stills Only (Free \(size))")
        case .shrinkable: String(localized: "Shrink \(count) Photos (Free About \(size))")
        case .move: String(localized: "Move \(count) Photos (\(size))")
        default: String(localized: "Delete \(count) Photos (Free \(size))")
        }
    }

    private func confirmTitle(_ selected: [PhotoAsset]) -> String {
        switch category {
        case .live: String(localized: "Remove the motion from \(selected.count) Live Photos?")
        case .shrinkable: String(localized: "Shrink \(selected.count) photos?")
        default: String(localized: "Delete \(selected.count) photos?")
        }
    }

    private var confirmMessage: String {
        switch category {
        case .live, .shrinkable:
            String(localized: "The new photos are saved and checked first. Then iOS asks once to delete the originals, which stay in Recently Deleted for 30 days.")
        default:
            String(localized: "They stay in Photos › Recently Deleted for 30 days. With iCloud Photos on, they're deleted from your other devices too.")
        }
    }

    private func act(on selected: [PhotoAsset]) {
        message = nil
        switch category {
        case .live: copies.start(selected, operation: .still)
        case .shrinkable: copies.start(selected, operation: .shrink(preset))
        case .move: move(selected)
        default: Task { await delete(selected) }
        }
    }

    private func move(_ selected: [PhotoAsset]) {
        let movable = selected.filter { PhotoCategory.move.matches($0) }.map { VideoAsset(photo: $0) }
        if !movable.isEmpty { moving = MoveRequest(videos: movable) }
    }

    private func delete(_ selected: [PhotoAsset]) async {
        isDeleting = true
        defer { isDeleting = false }
        let bytes = savedBytes(selected)
        do {
            try await library.deleteAssets(withIdentifiers: selected.map(\.id))
            let gone = Set(selected.map(\.id))
            photos.removeAll { gone.contains($0.id) }
            selection = []
            message = String(localized: "Deleted \(selected.count) photos, \(ByteFormatting.string(bytes)). Empty Photos › Recently Deleted to free it now.")
        } catch {
            // The user declined the iOS confirmation; nothing changed.
        }
    }

    private func summaryView(_ summary: PhotoCopyService.Summary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if summary.copies > 0 {
                Label(summary.deleted
                      ? String(localized: "Replaced \(summary.copies) photos, saving \(ByteFormatting.string(summary.savedBytes)). Empty Photos › Recently Deleted to free it now.")
                      : String(localized: "Saved \(summary.copies) smaller copies. The originals are still there; delete them from the Photos screen to free \(ByteFormatting.string(summary.savedBytes))."),
                      systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
            }
            if summary.skipped > 0 {
                Text("\(summary.skipped) photos wouldn't get much smaller and were left as they are.").foregroundStyle(.secondary)
            }
            if summary.failed > 0 {
                Text("\(summary.failed) photos couldn't be done and are unchanged.").foregroundStyle(.orange)
                if let message = summary.message { Text(message).foregroundStyle(.secondary) }
            }
        }
        .font(.subheadline)
    }
}

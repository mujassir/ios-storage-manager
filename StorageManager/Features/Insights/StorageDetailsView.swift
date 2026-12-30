import SwiftUI
import Charts

/// Where the space goes and how it changes: the breakdown, growth over time, and what each month, album and
/// place takes.
struct StorageDetailsView: View {
    enum Grouping: String, CaseIterable, Identifiable {
        case months, albums, places
        var id: String { rawValue }

        var title: String {
            switch self {
            case .months: String(localized: "Months")
            case .albums: String(localized: "Albums")
            case .places: String(localized: "Places")
            }
        }
    }

    private struct Year: Identifiable {
        let year: Int
        let bytes: Int64
        let months: [MediaGroup]
        var id: Int { year }
    }

    @Environment(LibraryScanner.self) private var scanner
    @Environment(PhotoScanner.self) private var photoScanner
    @Environment(PhotoLibraryService.self) private var library
    @Environment(VideoInsightService.self) private var insights
    @Environment(StorageSummaries.self) private var summaries
    @Environment(StorageWatch.self) private var watch

    @State private var grouping: Grouping = .months
    @State private var years: [Year] = []
    @State private var albums: [MediaGroup] = []
    @State private var places: [MediaGroup] = []
    @State private var isLoading = false

    var body: some View {
        List {
            if let breakdown = summaries.breakdown {
                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        BreakdownBar(breakdown: breakdown)
                        BreakdownLegend(breakdown: breakdown)
                    }
                    .padding(.vertical, 4)
                    if breakdown.iCloudOnlyBytes > 0 {
                        LabeledContent("Only in iCloud Photos", value: ByteFormatting.string(breakdown.iCloudOnlyBytes))
                    }
                } footer: {
                    Text("Photos and videos are measured. Apps, System and Other is what's left; iOS doesn't let apps see how big other apps are.")
                }
            }

            growthSection

            Section {
                Picker("Group by", selection: $grouping) {
                    ForEach(Grouping.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                groups
            } header: {
                Text("Photos and Videos")
            }
        }
        .readableContentWidth()
        .navigationTitle("Storage Details")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(grouping.rawValue)-\(summaries.revision)") { await load() }
    }

    // MARK: Growth

    private var growthSection: some View {
        Section {
            if watch.history.samples.count > 1 {
                Chart(watch.history.samples) { sample in
                    AreaMark(x: .value("Date", sample.date), y: .value("Used", Double(sample.usedBytes) / 1_000_000_000))
                        .foregroundStyle(.tint.opacity(0.2))
                    LineMark(x: .value("Date", sample.date), y: .value("Used", Double(sample.usedBytes) / 1_000_000_000))
                        .foregroundStyle(.tint)
                }
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let gigabytes = value.as(Double.self) { Text(ByteFormatting.string(Int64(gigabytes * 1_000_000_000))) }
                        }
                    }
                }
                .frame(height: 160)
                .padding(.vertical, 6)
            }
            if let change = watch.history.recentChange() { Text(Self.describe(change)) }
            if let growth = watch.history.growth() {
                Text(Self.describe(growth))
            } else {
                Text("Offload saves one reading a day. After about two weeks you'll see how fast your storage fills up.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Over Time")
        }
    }

    static func describe(_ change: StorageHistory.Change) -> String {
        let size = ByteFormatting.string(abs(change.bytes))
        let days = change.days
        switch (change.bytes >= 0, change.main) {
        case (true, let kind?): return String(localized: "Up \(size) in the last \(days) days, mostly \(kind.title).")
        case (true, nil): return String(localized: "Up \(size) in the last \(days) days.")
        case (false, _): return String(localized: "Down \(size) in the last \(days) days.")
        }
    }

    static func describe(_ growth: StorageHistory.Growth) -> String {
        let size = ByteFormatting.string(abs(growth.bytesPerMonth))
        guard growth.bytesPerMonth > 0 else { return String(localized: "Your storage isn't growing.") }
        guard let days = growth.daysUntilFull else { return String(localized: "You add about \(size) a month.") }
        return String(localized: "You add about \(size) a month. At this pace it's full in about \(days) days.")
    }

    // MARK: Groups

    @ViewBuilder
    private var groups: some View {
        switch grouping {
        case .months:
            ForEach(years) { year in
                DisclosureGroup {
                    ForEach(year.months) { link($0) }
                } label: {
                    LabeledContent(String(year.year), value: ByteFormatting.string(year.bytes))
                }
            }
        case .albums:
            ForEach(albums) { link($0) }
            if albums.isEmpty && !isLoading { Text("No albums with photos or videos on this iPhone.").foregroundStyle(.secondary) }
        case .places:
            ForEach(places) { link($0) }
            if places.isEmpty && !isLoading { Text("No photos or videos with a place.").foregroundStyle(.secondary) }
        }
        if isLoading { ProgressView().frame(maxWidth: .infinity) }
    }

    private func link(_ group: MediaGroup) -> some View {
        NavigationLink {
            MediaGroupView(group: group)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.title)
                    Text("\(group.items.count) items").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(ByteFormatting.string(group.bytes)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        let videos = scanner.videos, photos = photoScanner.photos
        let items = await Task.detached(priority: .userInitiated) {
            videos.map { MediaItem($0) } + photos.map { MediaItem($0) }
        }.value
        switch grouping {
        case .months:
            years = await Task.detached(priority: .userInitiated) {
                MediaGrouper.years(items).map { Year(year: $0.year, bytes: $0.bytes, months: $0.months) }
            }.value
        case .albums:
            let found = await library.albums()
            albums = await Task.detached(priority: .userInitiated) { MediaGrouper.albums(found, items: items) }.value
        case .places:
            var squares = await Task.detached(priority: .userInitiated) { MediaGrouper.places(items) }.value
            for index in squares.indices {
                if Task.isCancelled { return }
                let first = squares[index].items[0]
                squares[index].title = await insights.placeName(latitude: first.latitude, longitude: first.longitude)
                places = MediaGrouper.mergedByTitle(squares)
            }
        }
    }
}

/// One month, album or place, largest first, to pick what to delete.
struct MediaGroupView: View {
    let group: MediaGroup

    @Environment(PhotoLibraryService.self) private var library
    @Environment(LibraryScanner.self) private var scanner
    @State private var selection: Set<String> = []
    @State private var deleted: Set<String> = []
    @State private var isDeleting = false
    @State private var confirmsDelete = false
    @State private var playing: VideoAsset?

    var body: some View {
        let items = group.items.filter { !deleted.contains($0.id) }
        let selected = items.filter { selection.contains($0.id) }
        let bytes = selected.reduce(Int64(0)) { $0 + $1.bytes }
        ScrollView {
            MediaGrid(items: items, selection: $selection) { item in
                playing = scanner.videos.first { $0.id == item.id }
            }
        }
        .navigationTitle(group.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button {
                confirmsDelete = true
            } label: {
                HStack {
                    Text("Delete \(selected.count) Items (Free \(ByteFormatting.string(bytes)))")
                    if isDeleting { ProgressView() }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .disabled(selected.isEmpty || isDeleting)
            .padding()
        }
        .confirmationDialog("Delete \(selected.count) items?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete \(selected.count) Items", role: .destructive) { Task { await delete(selected.map(\.id)) } }
        } message: {
            Text("They stay in Photos › Recently Deleted for 30 days. With iCloud Photos on, they're deleted from your other devices too.")
        }
        .fullScreenCover(item: $playing) { LocalVideoPlayerView(video: $0) }
    }

    private func delete(_ ids: [String]) async {
        isDeleting = true
        defer { isDeleting = false }
        // Declining the iOS confirmation throws and changes nothing.
        guard (try? await library.deleteAssets(withIdentifiers: ids)) != nil else { return }
        deleted.formUnion(ids)
        selection = []
    }
}

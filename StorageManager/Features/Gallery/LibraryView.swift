import SwiftUI
import SwiftData

/// Videos on their way to the cloud, then everything already moved, newest first.
struct LibraryView: View {
    @Binding var selectedTab: AppTab

    @Environment(\.modelContext) private var context
    @Environment(LibrarySearchInterpreter.self) private var interpreter
    @Environment(AppSettings.self) private var settings
    @Environment(RestoreService.self) private var restores
    @Environment(TransferEngine.self) private var transfers
    @Environment(PhotoLibraryService.self) private var photos
    @Query(sort: \MovedVideo.createdAt, order: .reverse) private var entries: [MovedVideo]

    /// Each item once, also while duplicates from another device wait to be merged.
    private var videos: [MovedVideo] { LibraryEntryMerger.unique(entries, prefers: isInPhotos) }

    @State private var searchText = ""
    @State private var criteria = SearchCriteria()
    @State private var isInterpreting = false
    @State private var providerFilter: ProviderKind?
    @State private var showProgress = false

    /// Videos chosen to move that haven't reached the cloud yet.
    private var pendingJobs: [TransferEngine.Job] { transfers.jobs.filter { !$0.state.isFinished } }

    private var filtered: [MovedVideo] {
        videos.filter { video in
            if let providerFilter, video.provider != providerFilter { return false }
            return criteria.matches(
                title: video.title, placeName: video.placeName, keywords: video.keywords,
                filename: video.originalFilename, createdAt: video.createdAt,
                durationSeconds: video.durationSeconds, provider: video.provider
            )
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if !pendingJobs.isEmpty {
                    Section {
                        ForEach(pendingJobs) { job in
                            Button { showProgress = true } label: { PendingRow(job: job) }
                                .buttonStyle(.plain)
                        }
                    } header: {
                        Text("Moving · \(pendingJobs.count)")
                    } footer: {
                        Text("Tap a video to see the move progress.")
                    }
                }

                Section {
                    if videos.isEmpty {
                        ContentUnavailableView(
                            "No Videos in the Cloud Yet",
                            systemImage: "icloud.and.arrow.up",
                            description: Text("Videos you move will appear here, ready to stream, share or restore.")
                        )
                    } else if filtered.isEmpty {
                        ContentUnavailableView.search(text: searchText)
                    }
                    if !criteria.isEmpty && !criteria.requireAllKeywords && !filtered.isEmpty {
                        aiCriteriaSummary
                    }
                    ForEach(filtered) { video in
                        NavigationLink(value: video) {
                            CloudVideoRow(video: video, isRestoring: isRestoring(video))
                        }
                        .contextMenu {
                            if !isInPhotos(video) {
                                Button("Restore to Photos", systemImage: "square.and.arrow.down") {
                                    Task { await restores.restore([video], deleteCloudCopy: false, context: context) }
                                }
                            }
                            if let url = video.shareURL {
                                ShareLink(item: url) { Label("Share Link", systemImage: "link") }
                            }
                        }
                    }
                } header: {
                    if !videos.isEmpty {
                        HStack(spacing: 12) {
                            Text(filtered.contains(where: \.isPhoto) ? "\(filtered.count) items · \(ByteFormatting.string(filtered.reduce(0) { $0 + $1.sizeBytes }))"
                                 : "\(filtered.count) videos · \(ByteFormatting.string(filtered.reduce(0) { $0 + $1.sizeBytes }))")
                            Spacer()
                            cloudFilterMenu
                        }
                    }
                }
            }
            .readableContentWidth()
            .navigationTitle("Cloud Library")
            .navigationDestination(for: MovedVideo.self) { video in
                CloudVideoDetailView(video: video, selectedTab: $selectedTab)
            }
            .searchable(text: $searchText, prompt: interpreter.isAvailable && settings.useAppleIntelligence
                        ? "Try “beach videos from last summer”" : "Search titles and places")
            .onChange(of: searchText) { _, text in
                // Live plain search while typing; Apple Intelligence runs on submit.
                criteria = .plain(text)
            }
            .onSubmit(of: .search) { Task { await interpret() } }
            .toolbar { toolbarContent }
            .sheet(isPresented: $showProgress) { TransferProgressView() }
        }
    }

    /// Restore is only offered for videos that aren't in Photos anymore.
    private func isInPhotos(_ video: MovedVideo) -> Bool {
        !video.originalAssetIdentifier.isEmpty && photos.asset(for: video.originalAssetIdentifier) != nil
    }

    private func isRestoring(_ video: MovedVideo) -> Bool {
        guard let state = restores.states[video.catalogID] else { return false }
        return state == .downloading || state == .saving
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if isInterpreting { ProgressView() }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if transfers.hasActivity {
                Button("Move Progress", systemImage: "arrow.up.circle") { showProgress = true }
            }
        }
    }

    /// Shows one cloud's videos or all of them; sits at the end of the list's header row.
    private var cloudFilterMenu: some View {
        Menu {
            Picker("Cloud", selection: $providerFilter) {
                Text("All Clouds").tag(ProviderKind?.none)
                ForEach(ProviderKind.allCases) { kind in
                    Label(kind.displayName, systemImage: kind.symbolName).tag(ProviderKind?.some(kind))
                }
            }
        } label: {
            Image(systemName: providerFilter == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                .font(.body.weight(.medium))
                .frame(minWidth: 32, minHeight: 32)
                .contentShape(.rect)
        }
        .accessibilityLabel("Cloud")
        .accessibilityValue(providerFilter?.displayName ?? "All Clouds")
    }

    private var aiCriteriaSummary: some View {
        var parts: [String] = []
        if !criteria.keywords.isEmpty { parts.append(criteria.keywords.joined(separator: ", ")) }
        if let from = criteria.fromDate { parts.append("from \(from.formatted(date: .abbreviated, time: .omitted))") }
        if let to = criteria.toDate { parts.append("to \(to.formatted(date: .abbreviated, time: .omitted))") }
        if criteria.minimumDurationSeconds > 0 { parts.append("over \(DurationFormatting.string(criteria.minimumDurationSeconds))") }
        if let provider = criteria.provider { parts.append("on \(provider.displayName)") }
        return Label(parts.joined(separator: " · "), systemImage: "apple.intelligence")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func interpret() async {
        guard settings.useAppleIntelligence, interpreter.isAvailable else {
            criteria = .plain(searchText)
            return
        }
        isInterpreting = true
        criteria = await interpreter.criteria(for: searchText)
        isInterpreting = false
    }
}

/// A video in the move queue: date, status and size, like a row on the Videos tab.
private struct PendingRow: View {
    let job: TransferEngine.Job

    var body: some View {
        HStack(spacing: 12) {
            AssetThumbnail(identifier: job.video.id)
            VStack(alignment: .leading, spacing: 4) {
                Text(job.video.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? job.video.filename)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if job.state.isWaitingForNetwork {
                        Image(systemName: "wifi.exclamationmark").accessibilityHidden(true)
                    }
                    Text(job.state == .waiting ? String(localized: "In queue") : job.state.label)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Text(ByteFormatting.string(job.video.sizeBytes))
                        .monospacedDigit()
                        .fontWeight(.medium)
                        .foregroundStyle(Color.primary)
                }
                .font(.subheadline)
                .foregroundStyle(job.state.isWaitingForNetwork ? Color.orange : Color.secondary)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// A moved video: title and cloud on line 1; date, length and size on line 2.
private struct CloudVideoRow: View {
    let video: MovedVideo
    let isRestoring: Bool

    var body: some View {
        HStack(spacing: 12) {
            CatalogThumbnail(data: video.thumbnailJPEG)
                .frame(width: 64, height: 64)
                .clipShape(.rect(cornerRadius: 10))
                .overlay {
                    if isRestoring {
                        ProgressView()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.black.opacity(0.3), in: .rect(cornerRadius: 10))
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(video.displayTitle).lineLimit(1)
                    Spacer(minLength: 8)
                    Image(systemName: video.provider.symbolName)
                        .font(.subheadline)
                        .foregroundStyle(video.provider.brandColor)
                        .accessibilityLabel(video.provider.displayName)
                }
                HStack(spacing: 6) {
                    if let date = video.createdAt {
                        Text(date.formatted(date: .abbreviated, time: .omitted))
                        Text("·").accessibilityHidden(true)
                    }
                    if video.isPhoto {
                        Image(systemName: "photo").accessibilityLabel("Photo")
                    } else {
                        Text(DurationFormatting.string(video.durationSeconds))
                    }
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
        }
        .accessibilityElement(children: .combine)
    }
}

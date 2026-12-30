import SwiftUI
import SwiftData

struct DashboardView: View {
    @Binding var selectedTab: AppTab
    let iCloudStatus: ICloudStatus

    @Environment(LibraryScanner.self) private var scanner
    @Environment(AccountManager.self) private var accounts
    @Environment(TransferEngine.self) private var transfers
    @Environment(AutoMoveService.self) private var autoMove
    @Environment(AutoShrinkService.self) private var autoShrink
    @Environment(VideoShrinkService.self) private var shrinker
    @Environment(ShrinkLabels.self) private var shrinkLabels
    @Environment(ShrinkRouter.self) private var shrinkRouter
    @Environment(AppSettings.self) private var settings
    @Environment(DuplicateFinder.self) private var duplicates
    @Environment(PhotoScanner.self) private var photoScanner
    @Environment(PhotoAnalyzer.self) private var photoAnalyzer
    @Environment(StorageSummaries.self) private var summaries
    @Environment(StorageWatch.self) private var storageWatch
    @Environment(RecentlyDeletedTracker.self) private var recentlyDeleted
    @Environment(\.modelContext) private var context
    @Query private var linkedAccounts: [LinkedAccount]
    @Query private var movedVideos: [MovedVideo]
    @AppStorage("videos.filter") private var videoFilter: VideoFilter = .all
    @State private var isFreeing = false
    @State private var freedMessage: String?
    @State private var showProgress = false
    @State private var isFreeingShrunk = false
    @State private var shrunkFreedMessage: String?
    /// Videos the Shrink sheet opens with (from the card, a link or Shortcuts).
    @State private var shrinkSelection: ShrinkSelection?
    @State private var showShrinkProgress = false
    @State private var nothingToShrink = false

    /// Verified in the cloud but still on this phone (auto-move, or deletion wasn't confirmed).
    private var pendingCleanup: [MovedVideo] {
        let onPhone = Set(scanner.videos.map(\.id))
        return movedVideos.filter { $0.isPendingCleanup && onPhone.contains($0.originalAssetIdentifier) }
    }

    /// Phone videos that aren't queued, moving or already verified in the cloud (those are in the Library).
    private var notYetMoved: [VideoAsset] {
        var hidden = Set(movedVideos.filter { $0.isVerified && !$0.originalAssetIdentifier.isEmpty }.map(\.originalAssetIdentifier))
        for job in transfers.jobs where !job.state.isFinished { hidden.insert(job.id) }
        return scanner.videos.filter { !hidden.contains($0.id) }
    }

    /// Videos the Shrink card suggests (on this iPhone, not shrunk copies, worth it), largest saving first.
    private var shrinkSuggestion: ShrinkSuggestion {
        suggestion(for: .card)
    }

    private func suggestion(for criteria: ShrinkCriteria) -> ShrinkSuggestion {
        let excluded = shrinker.activeIDs.union(autoShrink.waiting.map(\.originalID))
        return ShrinkSuggestion(videos: scanner.videos, criteria: criteria, copyPresets: shrinkLabels.presets, excluding: excluded)
    }

    /// Opens the Shrink sheet for a link or Shortcuts request, once the library and labels are read.
    private func openShrink(_ criteria: ShrinkCriteria) async {
        if scanner.lastScan == nil { await scanner.scan() }
        if shrinker.isRunning {
            showShrinkProgress = true
            return
        }
        // Read the labels of the likely picks first, so copies aren't suggested again.
        for video in suggestion(for: ShrinkCriteria(preset: criteria.preset, minimumSizeMB: criteria.minimumSizeMB,
                                                    olderThanDays: criteria.olderThanDays)).videos {
            await shrinkLabels.check(video)
        }
        let picks = suggestion(for: criteria)
        if picks.videos.isEmpty {
            nothingToShrink = true
        } else {
            shrinkSelection = ShrinkSelection(videos: picks.videos, preset: criteria.preset)
        }
    }

    private var shrinkSuggestionCard: some View {
        let suggestion = shrinkSuggestion
        return Card {
            Label("Shrink", systemImage: "arrow.down.right.and.arrow.up.left").font(.headline)
            Text(suggestion.title)
            Text("Smaller HEVC copies stay in Photos, made on this iPhone. No cloud account needed.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button {
                shrinkSelection = ShrinkSelection(videos: suggestion.videos, preset: ShrinkCriteria.card.preset)
            } label: {
                Text("Review \(suggestion.videos.count) Videos").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
    }

    private var activeShrinkCard: some View {
        Button {
            showShrinkProgress = true
        } label: {
            Card {
                Label(shrinker.pauseReason?.message ?? String(localized: "Shrinking \(min(shrinker.finishedCount + 1, shrinker.jobs.count)) of \(shrinker.jobs.count)"),
                      systemImage: shrinker.pauseReason?.systemImage ?? "arrow.down.right.and.arrow.up.left")
                    .font(.headline)
                ProgressView(value: shrinker.fractionCompleted)
                Text("Saved \(ByteFormatting.string(shrinker.savedBytesSoFar)) so far")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    /// Originals kept next to a shrunk copy (the overnight ones have their own card).
    private var shrunkPairs: [ShrunkPair] {
        let waiting = Set(autoShrink.waiting.map(\.originalID))
        let record = shrinker.record
        return ShrunkPairFinder.pairs(in: scanner.videos,
                                      copyPresets: shrinkLabels.presets.merging(record.copyPresets) { label, _ in label },
                                      knownOriginals: record.originals)
            .filter { !waiting.contains($0.original.id) && !shrinker.activeIDs.contains($0.original.id) }
    }

    /// "2 videos have a shrunk copy in Photos. Delete the originals to free 1.2 GB." When some have more
    /// than one copy, the extra copies are counted (and deleted) too.
    private func shrunkPairsSummary(_ pairs: [ShrunkPair], bytes: Int64) -> String {
        let extras = pairs.reduce(0) { $0 + $1.copies.count - 1 }
        let size = ByteFormatting.string(bytes)
        if extras == 0 {
            return String(localized: "\(pairs.count) videos have a shrunk copy in Photos. Delete the originals to free \(size).")
        }
        return String(localized: "\(pairs.count) videos have shrunk copies in Photos. Delete the originals and \(extras) extra copies to free \(size).")
    }

    private var shrunkPairsCard: some View {
        let pairs = shrunkPairs
        let bytes = pairs.reduce(0) { $0 + $1.savedBytes }
        return Card {
            Label("Originals with smaller copies", systemImage: "square.on.square").font(.headline)
            Text(shrunkPairsSummary(pairs, bytes: bytes))
                .foregroundStyle(.secondary)
            NavigationLink {
                ShrunkPairsView(pairs: shrunkPairs) { await scanner.scan() }
            } label: {
                Text("Review").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
    }

    /// Duplicate groups whose videos are all still in the library.
    private var duplicateGroups: [DuplicateGroup] {
        let ids = Set(scanner.videos.map(\.id))
        return duplicates.groups.filter { $0.videos.allSatisfy { ids.contains($0.id) } }
    }

    /// Before the first search (once there are videos), while searching, and when copies were found.
    private var showsDuplicatesCard: Bool {
        duplicates.isRunning || !duplicateGroups.isEmpty || (!duplicates.hasRun && scanner.videos.count > 1)
    }

    private func findDuplicates() {
        duplicates.run(videos: scanner.videos, excluding: DuplicateFinder.shrunkCopyIDs(labels: shrinkLabels, shrinker: shrinker),
                       userInitiated: true)
    }

    private var duplicatesCard: some View {
        let groups = duplicateGroups
        let extras = groups.reduce(0) { $0 + $1.videos.count - 1 }
        let bytes = groups.reduce(Int64(0)) { $0 + $1.savedBytes }
        return Card {
            Label("Duplicates", systemImage: "square.on.square.dashed").font(.headline)
            if duplicates.isRunning {
                Text(duplicates.isComparing ? String(localized: "Comparing videos…")
                     : String(localized: "Checking video \(duplicates.current) of \(duplicates.total)"))
                    .foregroundStyle(.secondary)
                ProgressView(value: duplicates.isComparing ? 1 : duplicates.fractionCompleted)
            } else if groups.isEmpty {
                Text("Find copies of the same video, including trimmed, re-saved and re-downloaded ones. Everything is checked on this device.")
                    .foregroundStyle(.secondary)
                Button(action: findDuplicates) {
                    Text("Find Duplicates").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
            if !groups.isEmpty {
                Text("\(extras) extra copies of your videos. Delete the extras to free \(ByteFormatting.string(bytes)).")
                    .foregroundStyle(.secondary)
                NavigationLink {
                    DuplicatesView()
                } label: {
                    Text("Review").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        }
    }

    /// Videos an earlier Shrink queued but didn't shrink (stopped, failed, or the app closed).
    private var unfinishedShrinks: [(video: VideoAsset, reason: String?)] {
        shrinker.unfinished(in: scanner.videos)
    }

    /// Videos an earlier Shrink left as they are on purpose (already efficient, slow-motion and so on).
    private var skippedShrinks: [(video: VideoAsset, reason: String?)] {
        shrinker.skipped(in: scanner.videos).map { ($0.video, $0.reason) }
    }

    /// "3 videos weren't shrunk (1.2 GB), so their originals are unchanged."
    private func unfinishedSummary(count: Int, bytes: Int64) -> String {
        String(localized: "\(count) videos weren't shrunk (\(ByteFormatting.string(bytes))), so their originals are unchanged.")
    }

    /// Each reason once, with how many videos it applies to, most common first.
    private func unfinishedReasons(_ items: [(video: VideoAsset, reason: String?)]) -> [UnfinishedReason] {
        var counts: [String: Int] = [:]
        for item in items {
            counts[item.reason ?? String(localized: "Offload closed before they were shrunk"), default: 0] += 1
        }
        return counts.map { UnfinishedReason(text: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.text < $1.text }
    }

    private var unfinishedShrinkCard: some View {
        let canResume = !unfinishedShrinks.isEmpty
        let items = unfinishedShrinks + skippedShrinks
        let bytes = items.reduce(Int64(0)) { $0 + $1.video.sizeBytes }
        let reasons = unfinishedReasons(items)
        return Card {
            Label(canResume ? "Shrink didn't finish" : "Some videos weren't shrunk", systemImage: "exclamationmark.circle")
                .font(.headline)
                .foregroundStyle(.orange)
            Text(unfinishedSummary(count: items.count, bytes: bytes))
                .foregroundStyle(.secondary)
            ForEach(reasons) { reason in
                Text("\(reason.count) · \(reason.text)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if canResume {
                Button {
                    shrinker.resumeUnfinished(in: scanner.videos)
                    showShrinkProgress = true
                } label: {
                    Text("Resume Shrinking").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
            }
            Button(canResume ? "Dismiss" : "OK", role: .cancel) { shrinker.forgetUnfinished() }
                .font(.footnote)
        }
    }

    /// Copies Overnight Shrink saved whose originals are still on this iPhone.
    private var overnightShrinks: [OvernightShrink] {
        autoShrink.waitingOriginals(in: scanner.videos)
    }

    private var autoMovePlan: [AutoMoveRule.Destination: [VideoAsset]] {
        autoMove.hasEnabledRules && !transfers.isRunning ? autoMove.plan(for: scanner.videos) : [:]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let message = iCloudStatus.message {
                        ErrorBanner(message: message, systemImage: "icloud.slash")
                    }
                    if let error = scanner.errorMessage {
                        ErrorBanner(message: error)
                    }
                    if transfers.isRunning {
                        activeTransferCard
                    }
                    if !pendingCleanup.isEmpty || freedMessage != nil {
                        cleanupCard
                    }
                    if shrinker.isRunning {
                        activeShrinkCard
                    } else if shrinkSuggestion.isWorthACard {
                        shrinkSuggestionCard
                    }
                    if !unfinishedShrinks.isEmpty || !skippedShrinks.isEmpty {
                        unfinishedShrinkCard
                    }
                    if !overnightShrinks.isEmpty || shrunkFreedMessage != nil {
                        overnightShrinkCard
                    }
                    if !shrunkPairs.isEmpty {
                        shrunkPairsCard
                    }
                    if showsDuplicatesCard {
                        duplicatesCard
                    }
                    if !autoMovePlan.isEmpty {
                        autoMoveCard
                    }
                    if recentlyDeleted.waitingBytes >= Self.recentlyDeletedThreshold {
                        recentlyDeletedCard
                    }
                    phoneCard
                    photosCard
                    cloudCard
                    suggestionsCard
                    biggestVideosCard
                    moreWaysCard
                }
                .padding()
            }
            .readableContentWidth()
            .navigationTitle("Storage")
            .refreshable { await refresh() }
            .task { if scanner.lastScan == nil { await refresh() } }
            .navigationDestination(isPresented: freeUpBinding) {
                FreeUpView(available: freeUpAmounts, selectedTab: $selectedTab, onStart: startFreeUpStep)
            }
            .sheet(isPresented: $showProgress) { TransferProgressView() }
            .sheet(item: $shrinkSelection) { selection in
                ShrinkSheet(videos: selection.videos, initialPreset: selection.preset,
                            onStartMove: { showProgress = true }) { showShrinkProgress = true }
            }
            .sheet(isPresented: $showShrinkProgress) { ShrinkProgressView() }
            .alert("Nothing to shrink", isPresented: $nothingToShrink) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("No videos on this iPhone would get much smaller. Shrunk copies, slow-motion, Cinematic and iCloud-only videos are left out.")
            }
            .onChange(of: shrinkRouter.pending, initial: true) { _, criteria in
                guard let criteria else { return }
                shrinkRouter.pending = nil
                Task { await openShrink(criteria) }
            }
        }
    }

    private func refresh() async {
        await scanner.scan()
        await accounts.refreshAllQuotas(linkedAccounts)
    }

    // MARK: Cards

    private var cleanupCard: some View {
        let bytes = pendingCleanup.reduce(0) { $0 + $1.sizeBytes }
        return Card {
            Label("Ready to free", systemImage: "sparkles").font(.headline).foregroundStyle(.green)
            if let freedMessage, pendingCleanup.isEmpty {
                Text(freedMessage)
                Text("To free the space now, empty Photos › Recently Deleted.").font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("\(pendingCleanup.count) videos are safely in your cloud and verified, but still on this iPhone.")
                    .foregroundStyle(.secondary)
                Button {
                    Task { await freeUp() }
                } label: {
                    HStack {
                        Text("Free \(ByteFormatting.string(bytes))")
                        if isFreeing { ProgressView() }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .disabled(isFreeing)
            }
        }
    }

    private var autoMoveCard: some View {
        let videos = autoMovePlan.values.flatMap { $0 }
        return Card {
            Label("Auto-move", systemImage: "wand.and.stars").font(.headline)
            Text("Your rules match \(videos.count) videos (\(ByteFormatting.string(videos.reduce(0) { $0 + $1.sizeBytes }))). They'll move overnight while charging, or you can move them now.")
                .foregroundStyle(.secondary)
            Button("Move Now") {
                for (destination, batch) in autoMovePlan.sorted(by: { $0.value.count > $1.value.count }).prefix(1) {
                    transfers.start(batch, destination: AutoMoveService.engineDestination(destination), deleteAfterMove: settings.deleteAfterMove, context: context)
                }
                showProgress = true
            }
            .buttonStyle(.glass)
        }
    }

    private var overnightShrinkCard: some View {
        let items = overnightShrinks
        let bytes = items.reduce(0) { $0 + $1.savedBytes }
        return Card {
            Label("Shrunk overnight", systemImage: "moon.stars").font(.headline).foregroundStyle(.green)
            if let shrunkFreedMessage, items.isEmpty {
                Text(shrunkFreedMessage)
                Text("To free the space now, empty Photos › Recently Deleted.").font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("\(items.count) videos were shrunk overnight. The smaller copies are in Photos; delete the originals to free the space.")
                    .foregroundStyle(.secondary)
                Button {
                    Task { await freeShrunkOriginals() }
                } label: {
                    HStack {
                        Text("Free \(ByteFormatting.string(bytes))")
                        if isFreeingShrunk { ProgressView() }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .disabled(isFreeingShrunk)
                Button("Keep Both", role: .cancel) { autoShrink.keepOriginals() }
                    .font(.footnote)
                    .disabled(isFreeingShrunk)
            }
        }
    }

    private func freeShrunkOriginals() async {
        isFreeingShrunk = true
        defer { isFreeingShrunk = false }
        do {
            let bytes = try await autoShrink.freeOriginals(in: scanner.videos)
            shrunkFreedMessage = String(localized: "Deleted the originals of your shrunk videos, \(ByteFormatting.string(bytes)).")
            await scanner.scan()
        } catch {
            // The user declined the iOS confirmation; nothing changed.
        }
    }

    private func freeUp() async {
        isFreeing = true
        defer { isFreeing = false }
        let bytes = pendingCleanup.reduce(0) { $0 + $1.sizeBytes }
        do {
            _ = try await transfers.freeUpVerifiedOriginals(context: context, onDevice: scanner.videos)
            freedMessage = String(localized: "Deleted \(ByteFormatting.string(bytes)) of videos that are safe in your cloud.")
            await scanner.scan()
        } catch {
            // The user declined the iOS confirmation; nothing changed.
        }
    }

    private var phoneCard: some View {
        Card {
            Label(UIDevice.current.model, systemImage: UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone").font(.headline)
            if let breakdown = summaries.breakdown {
                BreakdownBar(breakdown: breakdown)
            } else {
                UsageBar(used: scanner.deviceStorage.usedBytes, total: scanner.deviceStorage.totalBytes)
            }
            HStack {
                Text("\(ByteFormatting.string(scanner.deviceStorage.availableBytes)) free")
                Spacer()
                Text("of \(ByteFormatting.string(scanner.deviceStorage.totalBytes))")
            }
            .font(.subheadline).foregroundStyle(.secondary)
            if let breakdown = summaries.breakdown { BreakdownLegend(breakdown: breakdown) }
            if let growth = storageWatch.history.growth(), growth.bytesPerMonth > 0 {
                Text(StorageDetailsView.describe(growth)).font(.footnote).foregroundStyle(.secondary)
            }
            NavigationLink {
                StorageDetailsView()
            } label: {
                HStack {
                    Text("Storage Details")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            Divider()
            if scanner.isScanning && scanner.videos.isEmpty {
                ProgressView("Scanning videos…").frame(maxWidth: .infinity)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading) {
                        Text(ByteFormatting.string(scanner.totalVideoBytes)).font(.title.bold())
                        Text("in \(scanner.videos.count) videos").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text(ByteFormatting.string(scanner.reclaimableBytes)).font(.title3.bold()).foregroundStyle(.green)
                        Text("can be freed").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Button {
                    shrinkRouter.showsFreeUp = true
                } label: {
                    Text("Free Up Space").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
            }
        }
    }

    // MARK: Photos

    /// Less than this isn't worth a reminder.
    private static let recentlyDeletedThreshold: Int64 = 200_000_000

    private var recentlyDeletedCard: some View {
        Card {
            Label("Waiting in Recently Deleted", systemImage: "trash").font(.headline).foregroundStyle(.orange)
            Text("About \(ByteFormatting.string(recentlyDeleted.waitingBytes)) you deleted with Offload still takes space. iOS frees it after 30 days, or when you empty Photos › Recently Deleted.")
                .foregroundStyle(.secondary)
            RecentlyDeletedButtons()
        }
    }

    /// The ways to free space with photos, biggest first.
    private var photosCard: some View {
        let categories: [PhotoCategory] = [.screenshots, .live, .shrinkable, .saved]
        let top = categories.compactMap { category in summaries.categories[category].map { (category: category, totals: $0) } }
            .sorted { $0.totals.bytes > $1.totals.bytes }
            .prefix(3)
        return Card {
            Label("Photos", systemImage: "photo.on.rectangle").font(.headline)
            if photoScanner.photos.isEmpty && photoScanner.isScanning {
                ProgressView("Reading your photos…").frame(maxWidth: .infinity)
            } else {
                Text("\(photoScanner.photos.count) photos · \(ByteFormatting.string(photoScanner.onPhoneBytes))")
                    .foregroundStyle(.secondary)
                ForEach(top, id: \.category) { item in
                    HStack {
                        Text(item.category.title)
                        Spacer()
                        Text("\(item.totals.count) · \(ByteFormatting.string(item.totals.bytes))").foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
                NavigationLink {
                    PhotosView(selectedTab: $selectedTab)
                } label: {
                    Text("Clean Up Photos").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        }
    }

    private var moreWaysCard: some View {
        Card {
            Label("More Ways to Save", systemImage: "lightbulb").font(.headline)
            NavigationLink { FolderCleanupView() } label: {
                moreRow(String(localized: "Clean Up Files"), detail: String(localized: "Large, old and duplicate files in a folder"))
            }
            if let camera = summaries.camera, camera.isWorthATip {
                NavigationLink { CameraTipView(usage: camera) } label: {
                    moreRow(String(localized: "Camera Settings"),
                            detail: String(localized: "Recording in 1080p would save about \(ByteFormatting.string(camera.savingPerMonth)) a month"))
                }
            }
            NavigationLink { GuidesView() } label: {
                moreRow(String(localized: "Clear Other Apps"), detail: String(localized: "Steps for WhatsApp, Telegram, Messages and more"))
            }
        }
    }

    private func moreRow(_ title: String, detail: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Color.primary)
                Text(detail).font(.caption).foregroundStyle(Color.secondary)
            }
            .multilineTextAlignment(.leading)
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .contentShape(.rect)
    }

    // MARK: Free up space

    private var freeUpBinding: Binding<Bool> {
        Binding(get: { shrinkRouter.showsFreeUp }, set: { shrinkRouter.showsFreeUp = $0 })
    }

    /// What each step could free. A video counts once, in the first step that would take it.
    private var freeUpAmounts: [CleanupPlan.Kind: Int64] {
        let verified = pendingCleanup
        let pairs = shrunkPairs
        let groups = duplicateGroups.filter { $0.kind == .exact }
        let suggestion = shrinkSuggestion
        var taken = Set(verified.map(\.originalAssetIdentifier))
        taken.formUnion(pairs.map(\.original.id))
        taken.formUnion(overnightShrinks.map(\.originalID))
        taken.formUnion(groups.flatMap { $0.videos.map(\.id) })
        taken.formUnion(suggestion.videos.map(\.id))
        let old = notYetMoved.filter { $0.isLocallyAvailable && $0.isOlder(thanYears: 1) && !taken.contains($0.id) }
        let similar = photoAnalyzer.currentGroups(in: photoScanner.photos)
        return [
            .recentlyDeleted: recentlyDeleted.waitingBytes,
            .verifiedOriginals: verified.reduce(0) { $0 + $1.sizeBytes },
            .shrunkOriginals: pairs.reduce(0) { $0 + $1.savedBytes } + overnightShrinks.reduce(0) { $0 + $1.savedBytes },
            .duplicateVideos: groups.reduce(0) { $0 + $1.savedBytes },
            .shrinkVideos: suggestion.savedBytes,
            .shrinkPhotos: summaries.categories[.shrinkable]?.bytes ?? 0,
            .livePhotos: summaries.categories[.live]?.bytes ?? 0,
            .similarPhotos: similar.reduce(0) { $0 + $1.savedBytes },
            .oldScreenshots: summaries.oldScreenshots.bytes,
            .moveVideos: old.reduce(0) { $0 + $1.sizeBytes },
        ]
    }

    /// The steps that start here rather than on their own screen.
    private func startFreeUpStep(_ kind: CleanupPlan.Kind) {
        switch kind {
        case .shrinkVideos:
            shrinkSelection = ShrinkSelection(videos: shrinkSuggestion.videos, preset: ShrinkCriteria.card.preset)
        case .moveVideos:
            videoFilter = .old
            shrinkRouter.showsFreeUp = false
            selectedTab = .videos
        default:
            // Their cards are at the top of the Storage tab, with the details and the button.
            shrinkRouter.showsFreeUp = false
        }
    }

    private var cloudCard: some View {
        let connected = linkedAccounts.filter { accounts.isConnected($0) }
        let free = connected.compactMap { accounts.quota(for: $0)?.freeBytes }.reduce(0, +)
        let items = LibraryEntryMerger.unique(movedVideos)
        let movedBytes = items.reduce(0) { $0 + $1.sizeBytes }
        return Card {
            Button { selectedTab = .clouds } label: {
                HStack {
                    Label("Your cloud accounts", systemImage: "cloud").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the Clouds tab")
            if connected.isEmpty {
                Text("Connect a free cloud account to start moving videos.")
                    .foregroundStyle(.secondary)
                Button("Connect a Cloud") { selectedTab = .clouds }
                    .buttonStyle(.glassProminent)
            } else {
                HStack {
                    VStack(alignment: .leading) {
                        Text(ByteFormatting.string(free)).font(.title2.bold())
                        Text("free across \(connected.count) accounts")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text("\(items.count)").font(.title2.bold())
                        Text("videos · \(ByteFormatting.string(movedBytes))").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if linkedAccounts.count > connected.count {
                    Button("Reconnect \(linkedAccounts.count - connected.count) Accounts") { selectedTab = .clouds }
                        .font(.subheadline)
                }
            }
        }
    }

    private var suggestionsCard: some View {
        Card {
            Label("Suggestions", systemImage: "sparkles").font(.headline)
            ForEach([VideoFilter.large, .old, .screenRecordings]) { filter in
                let count = scanner.count(matching: filter)
                Button {
                    videoFilter = filter
                    selectedTab = .videos
                } label: {
                    HStack {
                        Text(filter.title)
                        Spacer()
                        Text("\(count) · \(ByteFormatting.string(scanner.bytes(matching: filter)))")
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .disabled(count == 0)
            }
        }
    }

    private var biggestVideosCard: some View {
        // The whole card opens the Videos tab.
        Button {
            videoFilter = .all
            selectedTab = .videos
        } label: {
            Card {
                HStack {
                    Label("Biggest videos", systemImage: "arrow.up.right.video").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                if scanner.videos.isEmpty {
                    Text(scanner.isScanning ? "Scanning…" : "No videos found.").foregroundStyle(.secondary)
                }
                ForEach(notYetMoved.prefix(5)) { video in
                    HStack(spacing: 12) {
                        AssetThumbnail(identifier: video.id, side: 48)
                        VStack(alignment: .leading) {
                            Text(video.creationDate?.formatted(date: .abbreviated, time: .omitted) ?? video.filename)
                            Text(DurationFormatting.string(video.durationSeconds)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(ByteFormatting.string(video.sizeBytes)).font(.subheadline.monospacedDigit())
                    }
                }
                if notYetMoved.count > 5 {
                    Text("See all videos").foregroundStyle(.tint)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the Videos tab")
    }

    /// Tapping anywhere opens the progress screen, where the Wi-Fi and mobile data options are.
    private var activeTransferCard: some View {
        Button { showProgress = true } label: {
            Card {
                HStack {
                    Label("Moving videos", systemImage: "arrow.up.circle").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                ProgressView(value: transfers.fractionCompleted)
                Text("\(transfers.finishedCount) of \(transfers.jobs.count) · \(ByteFormatting.string(transfers.completedBytes)) of \(ByteFormatting.string(transfers.totalBytes))")
                    .font(.subheadline).foregroundStyle(.secondary)
                if let reason = transfers.networkWaitReason {
                    Label(reason.message, systemImage: reason.systemImage)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows move progress")
    }
}

/// Rounded container used by dashboard sections.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: .rect(cornerRadius: 20))
    }
}

/// Videos to open the Shrink sheet with.
struct ShrinkSelection: Identifiable {
    let id = UUID()
    let videos: [VideoAsset]
    let preset: ShrinkPreset
}

/// Why some videos in an earlier Shrink weren't shrunk, and how many.
private struct UnfinishedReason: Identifiable {
    let text: String
    let count: Int
    var id: String { text }
}

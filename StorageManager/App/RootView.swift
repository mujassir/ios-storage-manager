import SwiftUI
import SwiftData
import StoreKit
import CoreData

enum AppTab: Hashable {
    case storage, videos, library, clouds, settings
}

/// Opened from widgets, notifications and the Files app: `offload://videos?filter=large`.
enum DeepLink: Equatable {
    case storage, cleanup, freeUp, library, clouds, settings
    case videos(VideoFilter?)
    /// Opens the Shrink sheet with suggested videos selected.
    case shrink(ShrinkCriteria)

    init?(url: URL) {
        guard url.scheme == AppConfig.urlScheme else { return nil }
        let filter = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "filter" }?.value.flatMap(VideoFilter.init(rawValue:))
        switch url.host() {
        case "storage", nil: self = .storage
        case "cleanup": self = .cleanup
        case "freeup": self = .freeUp
        case "library": self = .library
        case "clouds": self = .clouds
        case "settings": self = .settings
        case "videos": self = .videos(filter)
        case "shrink":
            self = .shrink(ShrinkCriteria(queryItems: URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []))
        default: return nil
        }
    }

    var tab: AppTab {
        switch self {
        case .storage, .cleanup, .freeUp, .shrink: .storage
        case .library: .library
        case .clouds: .clouds
        case .settings: .settings
        case .videos: .videos
        }
    }
}

struct RootView: View {
    let refreshExtensions: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(ReviewPromptTracker.self) private var reviewPrompt
    @Environment(LibraryScanner.self) private var scanner
    @Environment(SceneIndex.self) private var sceneIndex
    @Environment(DuplicateFinder.self) private var duplicates
    @Environment(TransferEngine.self) private var transfers
    @Environment(ShrinkLabels.self) private var shrinkLabels
    @Environment(VideoShrinkService.self) private var shrinker
    @Environment(AccountManager.self) private var accounts
    @Environment(AppLock.self) private var appLock
    @Environment(\.modelContext) private var context
    @Environment(\.requestReview) private var requestReview
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Query(sort: \LinkedAccount.linkedAt) private var linkedAccounts: [LinkedAccount]
    @Query private var movedVideos: [MovedVideo]
    @AppStorage("videos.filter") private var videoFilter: VideoFilter = .all

    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: AppTab = .storage
    @State private var welcomeBackDismissed = false
    @State private var lockWindow = LockWindowPresenter()
    @State private var iCloudStatus: ICloudStatus = .checking
    @State private var shrinkRouter = ShrinkRouter()

    private var shrunkCopyIDs: Set<String> {
        DuplicateFinder.shrunkCopyIDs(labels: shrinkLabels, shrinker: shrinker)
    }

    private var accountsNeedingReconnect: [LinkedAccount] {
        linkedAccounts.filter { !accounts.isConnected($0) }
    }

    private var shouldRequestReview: Bool {
        reviewPrompt.isPromptPending && settings.hasCompletedOnboarding
    }

    /// Shows Apple's own rating prompt (no custom pre-prompt, Guideline 5.6.1).
    /// iOS decides whether it actually appears; either way this version counts as asked.
    private func requestReviewIfPending() {
        guard shouldRequestReview else { return }
        reviewPrompt.markAskedThisVersion()
        requestReview()
    }

    var body: some View {
        Group {
            if settings.hasCompletedOnboarding {
                mainTabs
            } else {
                OnboardingView()
            }
        }
        // Covers the app, its sheets and its app-switcher snapshot until Face ID succeeds.
        .onChange(of: appLock.isLocked, initial: true) { _, locked in
            lockWindow.update(isLocked: locked, appLock: appLock, appearance: settings.appearance)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { Task { await appLock.unlockOnActivate() } }
        }
        // Applies to the whole window, including sheets and full-screen players.
        .preferredColorScheme(settings.appearance.colorScheme)
        // Fires after an eligible upload, or on launch if one was pending when the app closed.
        .onChange(of: shouldRequestReview, initial: true) { _, pending in
            if pending { requestReviewIfPending() }
        }
    }

    /// iPad with the bottom tab bar chosen in Settings, at full width (a narrow window already has it there).
    private var tabsAtBottom: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
            && horizontalSizeClass == .regular
            && settings.tabBarPosition == .bottom
    }

    private var mainTabs: some View {
        TabView(selection: $selectedTab) {
            Tab("Storage", systemImage: "internaldrive", value: AppTab.storage) {
                DashboardView(selectedTab: $selectedTab, iCloudStatus: iCloudStatus)
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
            Tab("Videos", systemImage: "video", value: AppTab.videos) {
                VideoListView(selectedTab: $selectedTab)
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
            Tab("Library", systemImage: "play.rectangle.on.rectangle", value: AppTab.library) {
                LibraryView(selectedTab: $selectedTab)
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
            Tab("Clouds", systemImage: "cloud", value: AppTab.clouds) {
                AccountsView()
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView(iCloudStatus: iCloudStatus)
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
        }
        // Tab bar on iPhone, sidebar on iPad and Mac.
        .tabViewStyle(.sidebarAdaptable)
        // A compact width puts the tab bar at the bottom; each tab above gets the real width back.
        .environment(\.horizontalSizeClass, tabsAtBottom ? .compact : horizontalSizeClass)
        .tabBarMinimizeBehavior(.onScrollDown)
        .environment(shrinkRouter)
        .onChange(of: shrinkRouter.pending) { _, pending in
            if pending != nil { selectedTab = .storage }
        }
        .onOpenURL { url in
            guard let link = DeepLink(url: url) else { return }
            if case .videos(let filter?) = link { videoFilter = filter }
            if case .shrink(let criteria) = link { shrinkRouter.open(criteria) }
            if case .freeUp = link { shrinkRouter.showsFreeUp = true }
            selectedTab = link.tab
        }
        // Keep the Files app and widgets in step with the library.
        .onChange(of: movedVideos.count) { refreshExtensions() }
        .onChange(of: linkedAccounts.count) { refreshExtensions() }
        .onChange(of: scanner.lastScan) {
            refreshExtensions()
            // Continue a move that was still queued when the app was closed.
            transfers.resumeSavedQueue(from: scanner.videos, context: context)
            // Learn what's in new videos so the Videos tab can search them ("beach", "water").
            sceneIndex.update(for: scanner.videos)
            // Read Shrink labels in the background for the Shrunk filter.
            shrinkLabels.checkAll(scanner.videos)
            // Forget shrink records of videos no longer in Photos.
            shrinker.pruneRecord(existing: Set(scanner.videos.map(\.id)))
            // Keep duplicates up to date once the user has looked for them (only new videos are read).
            if duplicates.hasRun {
                duplicates.run(videos: scanner.videos, excluding: shrunkCopyIDs, userInitiated: false)
            }
        }
        .modifier(PhotoFollower())
        .modifier(LibraryMergeFollower())
        .onChange(of: transfers.isRunning) { refreshExtensions() }
        .onChange(of: accounts.connectionRevision) { refreshExtensions() }
        // Coming back to the app: quietly rescan Photos and cloud space. The old list stays on screen until it finishes.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refreshInBackground() } }
        }
        .sheet(isPresented: whatsNewBinding) {
            WhatsNewView(features: WhatsNew.features(since: settings.lastSeenWhatsNewEdition)) {
                settings.lastSeenWhatsNewEdition = WhatsNew.edition
            }
        }
        .sheet(isPresented: welcomeBackBinding) {
            WelcomeBackView(accounts: accountsNeedingReconnect) {
                welcomeBackDismissed = true
            }
        }
        .task {
            accounts.removeDuplicateAccounts(context: context)
            refreshExtensions()
            iCloudStatus = await ICloudStatus.check()
        }
    }

    /// Skipped right after launch, when the first scan is still running or just finished.
    private func refreshInBackground() async {
        guard let last = scanner.lastScan, Date.now.timeIntervalSince(last) > 30, !scanner.isScanning else { return }
        await scanner.scan()
        await accounts.refreshAllQuotas(linkedAccounts)
    }

    /// After an update with new highlights; waits for the lock screen and the reconnect sheet.
    private var whatsNewBinding: Binding<Bool> {
        Binding(
            get: {
                settings.lastSeenWhatsNewEdition < WhatsNew.edition
                    // An iPad-only edition has nothing to show on iPhone.
                    && !WhatsNew.features(since: settings.lastSeenWhatsNewEdition).isEmpty
                    && !appLock.isLocked
                    && !welcomeBackBinding.wrappedValue
            },
            set: { if !$0 { settings.lastSeenWhatsNewEdition = WhatsNew.edition } }
        )
    }

    /// On a new iPhone, accounts arrive from iCloud without tokens: offer to reconnect them.
    private var welcomeBackBinding: Binding<Bool> {
        Binding(
            get: { !welcomeBackDismissed && !accountsNeedingReconnect.isEmpty },
            set: { if !$0 { welcomeBackDismissed = true } }
        )
    }
}


/// Merges duplicate library entries at launch, after iCloud brings in changes and when the app comes back.
/// Waits while a move or restore is running, because those hold on to entries.
private struct LibraryMergeFollower: ViewModifier {
    @Environment(LibraryEntryMerger.self) private var merger
    @Environment(TransferEngine.self) private var transfers
    @Environment(RestoreService.self) private var restores
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var pending: Task<Void, Never>?

    private var isBusy: Bool { transfers.isRunning || restores.isBusy }

    func body(content: Content) -> some View {
        content
            .task { merge() }
            .onReceive(NotificationCenter.default.publisher(for: NSPersistentCloudKitContainer.eventChangedNotification)
                .filter(LibraryEntryMerger.isFinishedImport)
                .receive(on: DispatchQueue.main)) { _ in mergeSoon() }
            .onChange(of: isBusy) { _, busy in if !busy { mergeSoon() } }
            .onChange(of: scenePhase) { _, phase in if phase == .active { mergeSoon() } }
    }

    /// iCloud delivers in batches: once they pause, merge what arrived.
    private func mergeSoon() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { merge() }
        }
    }

    private func merge() {
        guard !isBusy else { return }
        merger.run(context: context)
    }
}

/// Keeps the photo scan, its totals and the storage history in step with the library. On its own, so photo
/// progress doesn't redraw the tabs.
private struct PhotoFollower: ViewModifier {
    @Environment(LibraryScanner.self) private var scanner
    @Environment(PhotoScanner.self) private var photoScanner
    @Environment(PhotoAnalyzer.self) private var analyzer
    @Environment(PhotoCopyService.self) private var copies
    @Environment(StorageSummaries.self) private var summaries
    @Environment(StorageWatch.self) private var watch
    @Query private var moved: [MovedVideo]

    func body(content: Content) -> some View {
        content
            .onChange(of: scanner.lastScan) { Task { await photoScanner.scan() } }
            .onChange(of: photoScanner.lastScan) {
                Task {
                    await refresh()
                    // Only complete readings: videos alone would make the photos look like apps.
                    if let breakdown = summaries.breakdown { watch.record(breakdown) }
                }
                // Keep up to date once the user has asked for it (only new photos are looked at).
                if analyzer.hasRun { analyzer.run(photos: photoScanner.photos, userInitiated: false) }
            }
            .onChange(of: analyzer.lastRun) { Task { await refresh() } }
            .onChange(of: copies.copyIDs) { Task { await refresh() } }
            .onChange(of: moved.count) { Task { await refresh() } }
    }

    private func refresh() async {
        await summaries.refresh(
            device: scanner.deviceStorage, videos: scanner.videos, photos: photoScanner.photos,
            analyses: analyzer.analyses, copies: copies.copyIDs,
            inCloud: Set(moved.filter { $0.isPhoto && $0.isVerified }.map(\.originalAssetIdentifier)))
    }
}

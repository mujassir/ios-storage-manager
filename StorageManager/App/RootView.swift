import SwiftUI
import SwiftData
import StoreKit

enum AppTab: Hashable {
    case storage, videos, library, clouds, settings
}

/// Opened from widgets, notifications and the Files app: `offload://videos?filter=large`.
enum DeepLink: Equatable {
    case storage, cleanup, library, clouds, settings
    case videos(VideoFilter?)

    init?(url: URL) {
        guard url.scheme == AppConfig.urlScheme else { return nil }
        let filter = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "filter" }?.value.flatMap(VideoFilter.init(rawValue:))
        switch url.host() {
        case "storage", nil: self = .storage
        case "cleanup": self = .cleanup
        case "library": self = .library
        case "clouds": self = .clouds
        case "settings": self = .settings
        case "videos": self = .videos(filter)
        default: return nil
        }
    }

    var tab: AppTab {
        switch self {
        case .storage, .cleanup: .storage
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
    @Environment(TransferEngine.self) private var transfers
    @Environment(AccountManager.self) private var accounts
    @Environment(AppLock.self) private var appLock
    @Environment(\.modelContext) private var context
    @Environment(\.requestReview) private var requestReview
    @Query(sort: \LinkedAccount.linkedAt) private var linkedAccounts: [LinkedAccount]
    @Query private var movedVideos: [MovedVideo]
    @AppStorage("videos.filter") private var videoFilter: VideoFilter = .all

    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: AppTab = .storage
    @State private var welcomeBackDismissed = false
    @State private var iCloudStatus: ICloudStatus = .checking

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
        // Covers the app (and its app-switcher snapshot) until Face ID succeeds.
        .overlay {
            if appLock.isLocked || (settings.requireBiometricUnlock && scenePhase == .background) {
                LockScreenView()
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: appLock.isLocked)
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

    private var mainTabs: some View {
        TabView(selection: $selectedTab) {
            Tab("Storage", systemImage: "internaldrive", value: AppTab.storage) {
                DashboardView(selectedTab: $selectedTab, iCloudStatus: iCloudStatus)
            }
            Tab("Videos", systemImage: "video", value: AppTab.videos) {
                VideoListView(selectedTab: $selectedTab)
            }
            Tab("Library", systemImage: "play.rectangle.on.rectangle", value: AppTab.library) {
                LibraryView(selectedTab: $selectedTab)
            }
            Tab("Clouds", systemImage: "cloud", value: AppTab.clouds) {
                AccountsView()
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView(iCloudStatus: iCloudStatus)
            }
        }
        // Tab bar on iPhone, sidebar on iPad and Mac.
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(.onScrollDown)
        .onOpenURL { url in
            guard let link = DeepLink(url: url) else { return }
            if case .videos(let filter?) = link { videoFilter = filter }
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
        }
        .onChange(of: transfers.isRunning) { refreshExtensions() }
        .onChange(of: accounts.connectionRevision) { refreshExtensions() }
        // Coming back to the app: quietly rescan Photos and cloud space. The old list stays on screen until it finishes.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refreshInBackground() } }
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

    /// On a new iPhone, accounts arrive from iCloud without tokens: offer to reconnect them.
    private var welcomeBackBinding: Binding<Bool> {
        Binding(
            get: { !welcomeBackDismissed && !accountsNeedingReconnect.isEmpty },
            set: { if !$0 { welcomeBackDismissed = true } }
        )
    }
}

/// Shown over everything while the app is locked.
struct LockScreenView: View {
    @Environment(AppLock.self) private var appLock

    var body: some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.tint)
                Text("Offload is Locked")
                    .font(.title2.bold())
                Button {
                    Task { await appLock.unlock() }
                } label: {
                    Label("Unlock with \(appLock.method.title)", systemImage: appLock.method.systemImage)
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(appLock.isAuthenticating)
            }
            .padding()
        }
    }
}

import SwiftUI
import SwiftData
import AVFoundation

@main
struct StorageManagerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    private let environment: AppEnvironment

    init() {
        environment = AppEnvironment()
        environment.reviewPrompt.recordAppOpen()
        // Lets cloud videos keep playing in Picture in Picture.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup {
            RootView(refreshExtensions: environment.refreshExtensions)
                .environment(environment.settings)
                .environment(environment.reviewPrompt)
                .environment(environment.accounts)
                .environment(environment.scanner)
                .environment(environment.sceneIndex)
                .environment(environment.transfers)
                .environment(environment.restores)
                .environment(environment.shrinker)
                .environment(environment.shrinkLabels)
                .environment(environment.insights)
                .environment(environment.search)
                .environment(environment.photos)
                .environment(environment.autoMove)
                .environment(environment.autoShrink)
                .environment(environment.appLock)
                .environment(environment.duplicates)
                .environment(environment.libraryMerger)
                .environment(environment.recentlyDeleted)
                .environment(environment.photoScanner)
                .environment(environment.photoAnalyzer)
                .environment(environment.photoCopies)
                .environment(environment.storageWatch)
                .environment(environment.summaries)
        }
        .modelContainer(environment.container)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                environment.appLock.lockIfEnabled()
                environment.refreshExtensions()
                environment.transfers.remindIfWaiting()
                // Also asks iOS to continue a waiting move later in the background.
                environment.autoMove.schedule()
                environment.autoShrink.schedule()
                environment.storageWatch.schedule()
            case .active:
                environment.transfers.clearReminder()
                environment.reviewPrompt.recordAppOpen()
            default:
                break
            }
        }
    }
}

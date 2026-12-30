import Foundation
import SwiftData

/// Creates the app's long-lived services once and wires them together.
final class AppEnvironment {
    let container: ModelContainer
    let settings = AppSettings()
    let reviewPrompt = ReviewPromptTracker()
    let recentlyDeleted = RecentlyDeletedTracker()
    let photos: PhotoLibraryService
    let photoScanner: PhotoScanner
    let photoAnalyzer: PhotoAnalyzer
    let photoCopies: PhotoCopyService
    let storageWatch = StorageWatch()
    let summaries = StorageSummaries()
    let photosBackground = ContinuedProcessingCoordinator(identifier: AppConfig.photosTaskIdentifier)
    let accounts = AccountManager()
    let insights = VideoInsightService()
    let search = LibrarySearchInterpreter()
    let background = ContinuedProcessingCoordinator()
    let shrinkBackground = ContinuedProcessingCoordinator(identifier: AppConfig.shrinkTaskIdentifier)
    let duplicatesBackground = ContinuedProcessingCoordinator(identifier: AppConfig.duplicatesTaskIdentifier)
    let bridge = ExtensionBridge()
    let network = NetworkMonitor()
    let scanner: LibraryScanner
    let sceneIndex: SceneIndex
    let transfers: TransferEngine
    let restores: RestoreService
    let shrinker: VideoShrinkService
    let shrinkLabels: ShrinkLabels
    let autoMove: AutoMoveService
    let autoShrink: AutoShrinkService
    let appLock: AppLock
    let duplicates: DuplicateFinder
    let libraryMerger = LibraryEntryMerger()

    init() {
        container = Self.makeModelContainer()
        photos = PhotoLibraryService(recentlyDeleted: recentlyDeleted)
        photoScanner = PhotoScanner(library: photos)
        photoAnalyzer = PhotoAnalyzer(background: photosBackground)
        photoCopies = PhotoCopyService(photos: photos)
        appLock = AppLock(settings: settings)
        duplicates = DuplicateFinder(photos: photos, background: duplicatesBackground)
        scanner = LibraryScanner(photos: photos)
        sceneIndex = SceneIndex(photos: photos, insights: insights)
        shrinkLabels = ShrinkLabels(photos: photos)
        transfers = TransferEngine(
            photos: photos, accounts: accounts, insights: insights, settings: settings,
            background: background, network: network, reviewPrompt: reviewPrompt, labels: shrinkLabels
        )
        restores = RestoreService(photos: photos, accounts: accounts)
        shrinker = VideoShrinkService(photos: photos, labels: shrinkLabels, settings: settings, background: shrinkBackground)
        autoMove = AutoMoveService(photos: photos, transfers: transfers, container: container)
        autoShrink = AutoShrinkService(photos: photos, shrinker: shrinker, labels: shrinkLabels)
    }

    /// Writes the shared snapshot for the Files extension and widgets.
    func refreshExtensions() {
        bridge.refresh(context: container.mainContext, scanner: scanner, accounts: accounts)
    }

    /// The catalog lives in the user's private CloudKit database, so it follows them to a new iPhone.
    /// If CloudKit can't be set up (e.g. a build without the iCloud capability), fall back to a local store.
    private static func makeModelContainer() -> ModelContainer {
        let schema = Schema([LinkedAccount.self, MovedVideo.self])
        // Without the iCloud entitlement CloudKit setup traps on a background queue rather than throwing,
        // so the try? below can't catch it; skip CloudKit entirely when the build has it disabled.
        if AppConfig.cloudKitEnabled,
           let container = try? ModelContainer(
               for: schema,
               configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .private(AppConfig.cloudKitContainer))
           ) {
            return container
        }
        let local = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: local)
        } catch {
            fatalError("Couldn't open the library database: \(error)")
        }
    }
}

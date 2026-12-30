import Foundation
import BackgroundTasks
import Observation
import UserNotifications

/// Keeps one storage reading a day and warns when the iPhone is almost full. iOS runs the background check
/// when it sees fit, usually about once a day, so a warning can come late.
@Observable
final class StorageWatch {
    private(set) var history: StorageHistory
    /// Warn under this many gigabytes free; 0 is off.
    private(set) var limitGB: Int

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fileURL: URL
    private static let limitKey = "storageWatch.limitGB"
    private static let lastAlertKey = "storageWatch.lastAlert"
    private static let notificationID = "storage.low"

    init(defaults: UserDefaults = SharedContainer.defaults,
         fileURL: URL = SharedContainer.directory.appending(path: "storage-history.json")) {
        self.defaults = defaults
        self.fileURL = fileURL
        history = StorageHistory.load(from: fileURL)
        limitGB = defaults.integer(forKey: Self.limitKey)
        _ = BGTaskScheduler.shared.register(forTaskWithIdentifier: AppConfig.storageCheckTaskIdentifier, using: .main) { @Sendable [weak self] task in
            let box = UncheckedSendableBox(task)
            MainActor.assumeIsolated { self?.handle(box.value) }
        }
    }

    /// After a scan, with the full breakdown.
    func record(_ breakdown: StorageBreakdown) {
        history.add(StorageSample(date: .now, breakdown: breakdown))
        history.save(to: fileURL)
    }

    // MARK: Low space

    /// Returns false when notifications aren't allowed; then the warning stays off.
    func setLimit(_ gigabytes: Int) async -> Bool {
        if gigabytes > 0 {
            let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
            guard allowed else { return false }
        }
        limitGB = gigabytes
        defaults.set(gigabytes, forKey: Self.limitKey)
        defaults.removeObject(forKey: Self.lastAlertKey)
        schedule()
        return true
    }

    func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: AppConfig.storageCheckTaskIdentifier)
        request.earliestBeginDate = Date.now.addingTimeInterval(12 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func handle(_ task: BGTask) {
        schedule()
        let box = UncheckedSendableBox(task)
        Task {
            await check()
            box.value.setTaskCompleted(success: true)
        }
    }

    func check() async {
        let device = DeviceStorage.current()
        history.add(StorageSample(date: .now, device: device))
        history.save(to: fileURL)
        guard LowSpace.shouldAlert(freeBytes: device.availableBytes, limitGB: limitGB,
                                   lastAlert: defaults.object(forKey: Self.lastAlertKey) as? Date) else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Only \(ByteFormatting.string(device.availableBytes)) free")
        content.body = String(localized: "Open Offload to see what you can free up.")
        content.sound = .default
        content.userInfo = [AppDelegate.linkKey: "\(AppConfig.urlScheme)://freeup"]
        let request = UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: nil)
        if (try? await UNUserNotificationCenter.current().add(request)) != nil {
            defaults.set(Date.now, forKey: Self.lastAlertKey)
        }
    }
}

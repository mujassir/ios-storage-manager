import Foundation
import BackgroundTasks
import UserNotifications
import Observation

/// Overnight Shrink: shrinks videos that match the user's rule while the iPhone charges, usually at night.
///
/// - A `BGProcessingTask` that requires external power runs the batch through `VideoShrinkService`, which
///   also pauses while the phone is hot. Copies are saved next to their originals.
/// - Originals are *not* deleted in the background: iOS needs the user to confirm deletions. They're kept
///   in a list until the user taps Free on the Storage tab, and a morning notification says how much that frees.
@Observable
final class AutoShrinkService {
    private static let ruleKey = "autoshrink.rule"
    private static let waitingKey = "autoshrink.waiting"
    private static let lastRunKey = "autoshrink.lastRun"
    private static let lastRunMessageKey = "autoshrink.lastRunMessage"

    private(set) var rule = AutoShrinkRule()
    /// Copies saved overnight whose originals are still on the iPhone.
    private(set) var waiting: [OvernightShrink] = []
    private(set) var lastRun: Date?
    private(set) var lastRunMessage: String?

    @ObservationIgnored private let photos: PhotoLibraryService
    @ObservationIgnored private let shrinker: VideoShrinkService
    @ObservationIgnored private let labels: ShrinkLabels
    @ObservationIgnored private let defaults = SharedContainer.defaults

    init(photos: PhotoLibraryService, shrinker: VideoShrinkService, labels: ShrinkLabels) {
        self.photos = photos
        self.shrinker = shrinker
        self.labels = labels
        if let data = defaults.data(forKey: Self.ruleKey), let saved = try? JSONDecoder().decode(AutoShrinkRule.self, from: data) {
            rule = saved
        }
        if let data = defaults.data(forKey: Self.waitingKey),
           let saved = try? JSONDecoder().decode([OvernightShrink].self, from: data) {
            waiting = saved
        }
        lastRun = defaults.object(forKey: Self.lastRunKey) as? Date
        lastRunMessage = defaults.string(forKey: Self.lastRunMessageKey)
        _ = BGTaskScheduler.shared.register(forTaskWithIdentifier: AppConfig.autoShrinkTaskIdentifier, using: .main) { @Sendable [weak self] task in
            let box = UncheckedSendableBox(task)
            MainActor.assumeIsolated { self?.handle(box.value) }
        }
    }

    // MARK: Rule

    func save(_ rule: AutoShrinkRule) {
        let wasEnabled = self.rule.isEnabled
        self.rule = rule
        defaults.set(try? JSONEncoder().encode(rule), forKey: Self.ruleKey)
        if rule.isEnabled {
            if !wasEnabled {
                Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
            }
            schedule()
        } else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: AppConfig.autoShrinkTaskIdentifier)
        }
    }

    /// Videos the rule would shrink tonight, from what's known now (labels read so far).
    func plan(for videos: [VideoAsset]) -> [VideoAsset] {
        rule.plan(videos, copyPresets: labels.presets, excluding: Set(waiting.map(\.originalID)))
    }

    // MARK: Waiting originals

    /// Originals still on the iPhone (ones the user deleted themselves drop out).
    func waitingOriginals(in videos: [VideoAsset]) -> [OvernightShrink] {
        let onPhone = Set(videos.map(\.id))
        return waiting.filter { onPhone.contains($0.originalID) }
    }

    /// Deletes the originals of the overnight copies, with one iOS confirmation. Returns the bytes freed;
    /// throws if the user declines (then nothing changes).
    func freeOriginals(in videos: [VideoAsset]) async throws -> Int64 {
        let items = waitingOriginals(in: videos)
        // Only delete an original while its copy is still in Photos.
        let safe = items.filter { photos.asset(for: $0.copyID) != nil }
        guard !safe.isEmpty else {
            setWaiting([])
            return 0
        }
        try await photos.deleteVideos(withIdentifiers: safe.map(\.originalID))
        let freed = Set(safe.map(\.originalID))
        setWaiting(waiting.filter { !freed.contains($0.originalID) && photos.asset(for: $0.copyID) != nil })
        return safe.reduce(0) { $0 + $1.savedBytes }
    }

    /// Stops offering to free these originals (the user wants to keep both).
    func keepOriginals() {
        setWaiting([])
    }

    private func setWaiting(_ items: [OvernightShrink]) {
        waiting = items
        defaults.set(try? JSONEncoder().encode(items), forKey: Self.waitingKey)
    }

    // MARK: Background

    /// Asks iOS for a run while charging, at least an hour from now (iOS usually picks the night).
    func schedule() {
        guard rule.isEnabled else { return }
        let request = BGProcessingTaskRequest(identifier: AppConfig.autoShrinkTaskIdentifier)
        request.requiresExternalPower = true
        request.requiresNetworkConnectivity = false
        request.earliestBeginDate = Date.now.addingTimeInterval(60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func handle(_ task: BGTask) {
        let work = Task { await self.run() }
        task.expirationHandler = { @Sendable in work.cancel() }
        Task {
            let finished = await work.value
            task.setTaskCompleted(success: finished)
            schedule()
        }
    }

    /// Shrinks what the rule matches. Returns false if it was cut short.
    @discardableResult
    func run() async -> Bool {
        guard rule.isEnabled, !shrinker.isRunning else { return true }
        guard let videos = try? await photos.scanVideos() else { return false }
        let waitingIDs = Set(waiting.map(\.originalID))
        // Read the labels of the rule's videos first (file header only), so copies aren't shrunk again.
        for video in videos where rule.matches(video) && !waitingIDs.contains(video.id) {
            if Task.isCancelled { return false }
            await labels.check(video)
        }
        let batch = plan(for: videos)
        guard !batch.isEmpty else {
            record(message: String(localized: "Nothing new to shrink."))
            return true
        }

        let saved = await shrinker.runUnattended(batch, preset: rule.preset)
        let finished = !Task.isCancelled
        if !saved.isEmpty {
            let now = Date.now
            let added = saved.map { OvernightShrink(originalID: $0.originalID, copyID: $0.copyID, savedBytes: $0.savedBytes, date: now) }
            let addedIDs = Set(added.map(\.originalID))
            setWaiting(waiting.filter { !addedIDs.contains($0.originalID) } + added)
        }
        let bytes = saved.reduce(0) { $0 + $1.savedBytes }
        record(message: saved.isEmpty
               ? (finished ? String(localized: "Nothing new to shrink.") : String(localized: "Stopped before the first video finished."))
               : String(localized: "Shrunk \(saved.count) videos, \(ByteFormatting.string(bytes)) to free."))
        if !saved.isEmpty { await notifyReadyToFree() }
        return finished
    }

    private func record(message: String) {
        lastRun = .now
        lastRunMessage = message
        defaults.set(lastRun, forKey: Self.lastRunKey)
        defaults.set(message, forKey: Self.lastRunMessageKey)
    }

    /// One notification for everything waiting, replacing yesterday's: in the morning if the run ended at night.
    private func notifyReadyToFree() async {
        let count = waiting.count
        let bytes = waiting.reduce(0) { $0 + $1.savedBytes }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "\(count) videos shrunk overnight")
        content.body = String(localized: "Smaller copies are in Photos. Open Offload to free \(ByteFormatting.string(bytes)).")
        content.sound = .default
        let trigger = OvernightNotificationTime.deliveryComponents(finishedAt: .now)
            .map { UNCalendarNotificationTrigger(dateMatching: $0, repeats: false) }
        let request = UNNotificationRequest(identifier: "autoshrink.done", content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }
}

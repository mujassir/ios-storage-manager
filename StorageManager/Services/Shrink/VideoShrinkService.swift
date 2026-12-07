import Foundation
import UIKit
import Observation
import UserNotifications

/// Why shrinking is waiting before it carries on.
nonisolated enum ShrinkPauseReason: Equatable, Sendable {
    case hot, lowBattery, lowPowerMode

    var message: String {
        switch self {
        case .hot: String(localized: "Paused while your iPhone cools down.")
        case .lowBattery: String(localized: "Paused: battery below \(Percent.string(0.2)). Plug in to continue.")
        case .lowPowerMode: String(localized: "Paused while Low Power Mode is on.")
        }
    }

    var systemImage: String {
        switch self {
        case .hot: "thermometer.high"
        case .lowBattery: "battery.25"
        case .lowPowerMode: "battery.50"
        }
    }

    /// The rules, as plain values so they can be tested.
    static func reason(thermal: ProcessInfo.ThermalState, batteryLevel: Float, isCharging: Bool,
                       lowPowerMode: Bool, pauseOnLowPower: Bool) -> ShrinkPauseReason? {
        if thermal == .serious || thermal == .critical { return .hot }
        // batteryLevel is -1 when unknown (Simulator).
        if !isCharging && batteryLevel >= 0 && batteryLevel < 0.2 { return .lowBattery }
        if lowPowerMode && pauseOnLowPower { return .lowPowerMode }
        return nil
    }
}

/// Re-encodes large videos on the iPhone to smaller HEVC copies and keeps them in Photos, with no cloud account.
///
/// For each video: export the original (downloads from iCloud if needed) → re-encode → check the copy
/// (picture, length, smaller) → save it to Photos next to the original. When the batch ends, the originals
/// of verified copies are deleted in one batch, which iOS asks the user to confirm; they stay in Recently
/// Deleted for 30 days. Same safety rule as Move: nothing is deleted unless its replacement checked out.
@Observable
final class VideoShrinkService {
    enum JobState: Equatable {
        case waiting
        case downloading(Double)
        case encoding(Double)
        case saving
        /// Saved as a smaller copy; the value is the bytes it saves once the original is deleted.
        case shrunk(Int64)
        case skipped(String)
        case failed(String)
        case cancelled

        var isFinished: Bool {
            switch self {
            case .shrunk, .skipped, .failed, .cancelled: true
            default: false
            }
        }

        var label: String {
            switch self {
            case .waiting: String(localized: "Waiting")
            case .downloading(let p):
                p > 0 ? String(localized: "Downloading from iCloud \(Percent.string(p))") : String(localized: "Preparing")
            case .encoding(let p): String(localized: "Shrinking \(Percent.string(p))")
            case .saving: String(localized: "Saving to Photos")
            case .shrunk(let saved): String(localized: "Saves \(ByteFormatting.string(saved))")
            case .skipped(let reason), .failed(let reason): reason
            case .cancelled: String(localized: "Cancelled")
            }
        }
    }

    struct Job: Identifiable {
        let video: VideoAsset
        let preset: ShrinkPreset
        var state: JobState = .waiting
        var progress: Double = 0
        var newAssetID: String?
        /// Skipped because it's already a copy Shrink made, not an original left behind.
        var isCopy = false
        var id: String { video.id }
    }

    struct Summary: Equatable {
        var shrunkCount = 0
        var skippedCount = 0
        var failedCount = 0
        /// Stopped before they were shrunk (by the user, or because iOS ended the background time).
        var cancelledCount = 0
        /// Bytes the copies save compared with their originals.
        var savedBytes: Int64 = 0
        var deletedOriginals = false
        var deletionDeclined = false
        /// The originals were kept on purpose (the user turned off deleting them).
        var keptOriginals = false
    }

    private(set) var jobs: [Job] = []
    private(set) var isRunning = false
    private(set) var isWaitingToDelete = false
    private(set) var summary: Summary?
    private(set) var pauseReason: ShrinkPauseReason?
    /// Copies saved and videos not yet shrunk, kept across launches (see `ShrinkRecord`).
    private(set) var record: ShrinkRecord {
        didSet { if record != oldValue { record.save(to: SharedContainer.defaults) } }
    }
    @ObservationIgnored private let photos: PhotoLibraryService
    @ObservationIgnored private let labels: ShrinkLabels
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let background: ContinuedProcessingCoordinator
    @ObservationIgnored private let encoder = VideoReencoder()
    @ObservationIgnored private let pauseState = PauseState()
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var currentJob: (id: String, task: Task<Void, Error>)?
    @ObservationIgnored private var deleteOriginals = true
    /// Running from Overnight Shrink's background task: no one to confirm deletes or reopen the app.
    @ObservationIgnored private var isUnattended = false

    init(photos: PhotoLibraryService, labels: ShrinkLabels, settings: AppSettings, background: ContinuedProcessingCoordinator) {
        self.photos = photos
        self.labels = labels
        self.settings = settings
        self.background = background
        record = ShrinkRecord.load(from: SharedContainer.defaults)
        ShrinkCalibration.load(from: SharedContainer.defaults)
    }

    var hasActivity: Bool { isRunning || summary != nil }
    var finishedCount: Int { jobs.filter(\.state.isFinished).count }
    var fractionCompleted: Double {
        guard !jobs.isEmpty else { return 0 }
        return jobs.reduce(0) { $0 + ($1.state.isFinished ? 1 : $1.progress) } / Double(jobs.count)
    }
    /// Bytes saved so far by copies already in Photos.
    var savedBytesSoFar: Int64 {
        jobs.reduce(0) { total, job in
            if case .shrunk(let saved) = job.state { total + saved } else { total }
        }
    }
    /// Videos waiting or being shrunk (hidden from selection on the Videos screen).
    var activeIDs: Set<String> { Set(jobs.filter { !$0.state.isFinished }.map(\.id)) }

    // MARK: Control

    /// Starts shrinking, or adds the videos to the batch already running (with its delete choice).
    func start(_ videos: [VideoAsset], preset: ShrinkPreset, deleteOriginals: Bool) {
        if isRunning {
            let queued = Set(jobs.map(\.id))
            let added = videos.filter { !queued.contains($0.id) }.map { Job(video: $0, preset: preset) }
            jobs += added
            if !isUnattended { remember(added) }
            return
        }
        guard !videos.isEmpty else { return }
        begin(videos.map { Job(video: $0, preset: preset) }, deleteOriginals: deleteOriginals)
    }

    /// Shrinks again the videos an earlier batch didn't finish, each with the quality it was queued with.
    func resumeUnfinished(in library: [VideoAsset]) {
        guard !isRunning else { return }
        let byID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let items = record.unfinished.compactMap { item in byID[item.id].map { (item, $0) } }
        guard !items.isEmpty else { return }
        begin(items.map { Job(video: $0.1, preset: $0.0.preset) },
              deleteOriginals: items.contains { $0.0.deleteOriginals })
    }

    /// The videos to show in the Storage tab's "didn't finish" card: queued earlier, not shrunk, still in Photos.
    func unfinished(in library: [VideoAsset]) -> [(video: VideoAsset, reason: String?)] {
        guard !isRunning else { return [] }
        let byID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return record.unfinished.compactMap { item in byID[item.id].map { ($0, item.reason) } }
    }

    /// The videos an earlier Shrink left as they are on purpose, with why, still in Photos.
    func skipped(in library: [VideoAsset]) -> [(video: VideoAsset, reason: String)] {
        guard !isRunning else { return [] }
        let byID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return record.skipped.compactMap { item in byID[item.id].map { ($0, item.reason) } }
    }

    /// The user doesn't want to resume the unfinished videos.
    func forgetUnfinished() {
        record.forgetUnfinished()
    }

    /// Forgets videos that left Photos. Call with a complete scan of the library.
    func pruneRecord(existing: Set<String>) {
        guard !isRunning else { return }
        record.prune(existing: existing)
    }

    private func begin(_ newJobs: [Job], deleteOriginals: Bool) {
        if deleteOriginals { askForNotificationsOnce() }
        jobs = newJobs
        summary = nil
        isRunning = true
        self.deleteOriginals = deleteOriginals
        remember(newJobs)
        runTask = Task { [weak self] in await self?.run() }
    }

    /// Notes queued videos, so a batch that doesn't end normally can be resumed.
    private func remember(_ queued: [Job]) {
        for job in queued {
            record.queue([job.id], preset: job.preset, deleteOriginals: deleteOriginals)
        }
    }

    /// A copy saved by an unattended run, with its original still in Photos.
    struct SavedCopy: Equatable {
        let originalID: String
        let copyID: String
        let savedBytes: Int64
    }

    /// Shrinks videos from a background task (Overnight Shrink) and waits until done. Originals are kept,
    /// because iOS needs the user to confirm deleting them. Cancelling the calling task stops the batch;
    /// copies already saved stay. Returns nothing if a shrink is already running.
    func runUnattended(_ videos: [VideoAsset], preset: ShrinkPreset) async -> [SavedCopy] {
        guard !isRunning, !videos.isEmpty else { return [] }
        jobs = videos.map { Job(video: $0, preset: preset) }
        summary = nil
        isRunning = true
        deleteOriginals = false
        isUnattended = true
        let task = Task { [weak self] in await self?.run(); return }
        runTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancelAll() }
        }
        isUnattended = false
        let saved: [SavedCopy] = jobs.compactMap { job in
            guard case .shrunk(let bytes) = job.state, let copyID = job.newAssetID else { return nil }
            return SavedCopy(originalID: job.video.id, copyID: copyID, savedBytes: bytes)
        }
        // The Storage tab shows the result; no progress screen to come back to.
        dismiss()
        return saved
    }

    /// Cancels one video: stops it if it's being shrunk, or takes it out of the queue.
    func cancel(jobID: String) {
        if let currentJob, currentJob.id == jobID {
            currentJob.task.cancel()
        } else if let index = jobs.firstIndex(where: { $0.id == jobID }), !jobs[index].state.isFinished {
            jobs[index].state = .cancelled
        }
    }

    /// Cancels everything not finished. Copies already saved stay in Photos, and their originals are still
    /// offered for deletion.
    func cancelAll() {
        for index in jobs.indices where !jobs[index].state.isFinished && jobs[index].id != currentJob?.id {
            jobs[index].state = .cancelled
        }
        currentJob?.task.cancel()
    }

    /// Clears a finished batch from the screen.
    func dismiss() {
        guard !isRunning else { return }
        jobs = []
        summary = nil
    }

    // MARK: Batch

    private func run() async {
        let monitor = Task { [weak self] in await self?.monitorConditions() }
        defer { monitor.cancel() }
        if !isUnattended {
            background.begin(title: String(localized: "Shrinking \(jobs.count) videos"), subtitle: String(localized: "Starting…")) { [weak self] in
                self?.cancelAll()
            }
        }

        let workDirectory = FileManager.default.temporaryDirectory.appending(path: "Shrink/\(UUID().uuidString)")
        var result = Summary()
        var originalsToDelete: [String] = []

        var index = 0
        repeat {
            while index < jobs.count {
                defer { index += 1 }
                if jobs[index].state.isFinished { continue }
                let video = jobs[index].video
                if let reason = ShrinkEligibility.reason(for: video) {
                    jobs[index].state = .skipped(reason)
                    continue
                }
                await runJob(at: index, workDirectory: workDirectory)
                if case .shrunk = jobs[index].state { originalsToDelete.append(video.id) }
                reportProgress()
            }

            // One confirmation for the whole batch; deleting needs the app on screen.
            if deleteOriginals && !originalsToDelete.isEmpty {
                isWaitingToDelete = true
                if UIApplication.shared.applicationState != .active {
                    // Shrinking is done; only the user's approval is left. End the background task now, as done,
                    // so iOS doesn't time it out while it waits and call it failed.
                    let count = originalsToDelete.count
                    let ready = String(localized: "\(count) originals ready to delete")
                    background.complete(title: String(localized: "Shrunk \(count) videos"),
                                        subtitle: String(localized: "Awaiting approval: open Offload to delete the originals"))
                    notifyAwaitingApproval(title: ready, bytes: savedBytesSoFar)
                }
                while UIApplication.shared.applicationState != .active {
                    try? await Task.sleep(for: .seconds(1))
                }
                clearApprovalReminder()
                do {
                    try await photos.deleteVideos(withIdentifiers: originalsToDelete)
                    result.deletedOriginals = true
                    record.originalsDeleted(Set(originalsToDelete))
                } catch {
                    result.deletionDeclined = true
                }
                originalsToDelete = []
                isWaitingToDelete = false
            }
        } while index < jobs.count
        try? FileManager.default.removeItem(at: workDirectory)

        result.shrunkCount = jobs.filter { if case .shrunk = $0.state { true } else { false } }.count
        result.skippedCount = jobs.filter { if case .skipped = $0.state { true } else { false } }.count
        result.failedCount = jobs.filter { if case .failed = $0.state { true } else { false } }.count
        result.cancelledCount = jobs.filter { $0.state == .cancelled }.count
        if !isUnattended { recordOutcomes() }
        result.savedBytes = savedBytesSoFar
        result.keptOriginals = !deleteOriginals && result.shrunkCount > 0
        summary = result
        pauseReason = nil
        isRunning = false
        if !isUnattended { background.finish(success: result.failedCount == 0) }
    }

    /// Notes what each video came to: shrunk ones are done; skipped ones are noted with why, so the Storage tab
    /// can say why their originals are still there (copies Shrink made itself are just done); failed and
    /// stopped ones wait to be resumed.
    private func recordOutcomes() {
        for job in jobs {
            switch job.state {
            case .shrunk: record.finished(job.id)
            case .skipped(let reason):
                if job.isCopy { record.finished(job.id) } else { record.skipped(job.id, reason: reason) }
            case .failed(let reason): record.stopped(job.id, reason: reason)
            case .cancelled: record.stopped(job.id, reason: String(localized: "Stopped before it was shrunk"))
            default: break
            }
        }
    }

    // MARK: Approval reminder

    private static let approvalReminderID = "shrink.awaitingApproval"
    @ObservationIgnored private var didAskForNotifications = false

    /// Asked when a batch that deletes originals starts with the app on screen, so Offload can say when
    /// they're ready to delete. iOS only shows the question once.
    private func askForNotificationsOnce() {
        guard !didAskForNotifications, UIApplication.shared.applicationState == .active else { return }
        didAskForNotifications = true
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    private func notifyAwaitingApproval(title: String, bytes: Int64) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = String(localized: "Shrinking is done. Open Offload and approve deleting the originals to free \(ByteFormatting.string(bytes)).")
        content.sound = .default
        let request = UNNotificationRequest(identifier: Self.approvalReminderID, content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }

    private func clearApprovalReminder() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.approvalReminderID])
        center.removeDeliveredNotifications(withIdentifiers: [Self.approvalReminderID])
    }

    // MARK: One video

    /// Shrinks one video in its own task, so it can be cancelled without stopping the rest. If the encoder
    /// fails while Offload is in the background (iOS can take the hardware encoder away from a suspended
    /// app), it tries that video once more when Offload is open again.
    private func runJob(at index: Int, workDirectory: URL) async {
        var attempts = 0
        while true {
            attempts += 1
            let jobTask = Task { try await self.shrink(at: index, workDirectory: workDirectory) }
            currentJob = (jobs[index].id, jobTask)
            let failure: Error?
            do {
                try await jobTask.value
                failure = nil
            } catch {
                failure = error
            }
            currentJob = nil
            guard let failure else { return }
            if failure is CancellationError || jobTask.isCancelled {
                jobs[index].state = .cancelled
                return
            }
            if let error = failure as? ShrinkError, error.isSkip {
                if case .alreadyShrunk = error { jobs[index].isCopy = true }
                jobs[index].state = .skipped(error.localizedDescription)
                return
            }
            guard attempts < 2 && !isUnattended && UIApplication.shared.applicationState != .active else {
                jobs[index].state = .failed(failure.localizedDescription)
                return
            }
            // Cancelling it meanwhile (from the progress screen) marks it cancelled and ends the wait.
            jobs[index].state = .waiting
            jobs[index].progress = 0
            while UIApplication.shared.applicationState != .active && jobs[index].state == .waiting {
                try? await Task.sleep(for: .seconds(1))
            }
            guard jobs[index].state == .waiting else { return }
        }
    }

    private func shrink(at index: Int, workDirectory: URL) async throws {
        let video = jobs[index].video
        let preset = jobs[index].preset
        await waitWhilePaused()
        try Task.checkCancellation()

        // 1. The original's bytes (downloaded from iCloud when the phone only has a preview).
        jobs[index].state = .downloading(0)
        let directory = workDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = try await photos.exportOriginal(video, to: directory) { [weak self] fraction in
            Task { @MainActor in self?.update(index, state: .downloading(fraction), progress: fraction * 0.1) }
        }
        try Task.checkCancellation()

        // 2. Re-encode and check the copy.
        jobs[index].state = .encoding(0)
        let destination = directory.appending(path: "shrunk-\(UUID().uuidString).mov")
        let pause = pauseState
        let output = try await encoder.reencode(
            source: source, to: destination, preset: preset,
            shouldPause: { pause.isPaused }
        ) { [weak self] fraction in
            self?.update(index, state: .encoding(fraction), progress: 0.1 + fraction * 0.85)
        }
        try Task.checkCancellation()
        let originalBytes = (try? FileHasher.fileSize(of: source)) ?? video.sizeBytes
        // Teaches later estimates how this iPhone's encoder really does.
        ShrinkCalibration.recordResult(output.estimate, actualBytes: output.bytes, defaults: SharedContainer.defaults)

        // 3. Save next to the original. From here on it can't be cancelled halfway.
        jobs[index].state = .saving
        let newID = try await photos.saveShrunkCopy(fileURL: output.url, of: video)
        jobs[index].newAssetID = newID
        labels.record(copyID: newID, preset: preset)
        // Kept at once, so the original is still offered for deletion if the app closes before the batch ends.
        if !isUnattended { record.saved(copyID: newID, originalID: video.id, preset: preset) }
        jobs[index].progress = 1
        jobs[index].state = .shrunk(max(0, originalBytes - output.bytes))
    }

    private func update(_ index: Int, state: JobState, progress: Double) {
        guard jobs.indices.contains(index), !jobs[index].state.isFinished else { return }
        jobs[index].state = state
        jobs[index].progress = progress
        reportProgress()
    }

    private func reportProgress() {
        guard !isUnattended else { return }
        let subtitle = pauseReason?.message
            ?? "\(finishedCount) of \(jobs.count) · saved \(ByteFormatting.string(savedBytesSoFar))"
        background.update(fractionCompleted: fractionCompleted, subtitle: subtitle)
    }

    // MARK: Conditions

    /// Between videos, waits until the phone is cool and has battery.
    private func waitWhilePaused() async {
        while pauseReason != nil && !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
        }
    }

    /// Checks heat and battery every few seconds while shrinking. The encoder reads the result from its own queues.
    private func monitorConditions() async {
        UIDevice.current.isBatteryMonitoringEnabled = true
        defer { UIDevice.current.isBatteryMonitoringEnabled = false }
        while !Task.isCancelled {
            let device = UIDevice.current
            let reason = ShrinkPauseReason.reason(
                thermal: ProcessInfo.processInfo.thermalState,
                batteryLevel: device.batteryLevel,
                isCharging: device.batteryState == .charging || device.batteryState == .full,
                lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
                pauseOnLowPower: settings.pauseOnLowPower
            )
            if reason != pauseReason {
                pauseReason = reason
                pauseState.isPaused = reason != nil
                reportProgress()
            }
            try? await Task.sleep(for: .seconds(3))
        }
        pauseState.isPaused = false
    }
}

/// The current pause decision, readable from the encoder's queues.
nonisolated final class PauseState: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isPaused: Bool {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

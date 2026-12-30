import Foundation
import SwiftData
import UserNotifications
import UIKit
import Observation

/// Moves videos from Photos to the user's clouds:
/// export original → analyze (thumbnail, Vision, Apple Intelligence title) → upload → verify → catalog
/// → one batch delete from Photos → update each account's manifest.
///
/// Safety rule: a video is only deleted from the phone if the cloud reports the same size and checksum
/// as the exported original. Videos that are only in iCloud Photos are archived: copied, never deleted.
@Observable
final class TransferEngine {
    enum Destination: Hashable {
        case automatic
        case account(AccountKey)

        var preferredAccount: AccountKey? {
            if case .account(let key) = self { return key }
            return nil
        }
    }

    enum JobState: Equatable {
        case waiting
        case preparing(Double)
        case analyzing
        case uploading(Double)
        /// Downloading from iCloud Photos and uploading at the same time (an archive copy).
        case copyingFromICloud(Double)
        /// The upload is held back or retrying because of the connection; the reason says why.
        case waitingForNetwork(NetworkWaitReason)
        case verifying
        /// Making the smaller copy that stays on the iPhone ("Keep a smaller copy").
        case shrinking(Double)
        case moved
        /// Uploaded, but the cloud copy couldn't be verified, so the original stays on the phone.
        case keptOnPhone(String)
        case failed(String)
        case cancelled

        var isKeptOnPhone: Bool { if case .keptOnPhone = self { return true } else { return false } }
        var isFailed: Bool { if case .failed = self { return true } else { return false } }
        var isWaitingForNetwork: Bool { if case .waitingForNetwork = self { return true } else { return false } }

        var isFinished: Bool {
            switch self {
            case .moved, .keptOnPhone, .failed, .cancelled: true
            default: false
            }
        }

        var label: String {
            switch self {
            case .waiting: String(localized: "Waiting")
            case .preparing(let p):
                p > 0 ? String(localized: "Downloading from iCloud \(Percent.string(p))") : String(localized: "Preparing")
            case .analyzing: String(localized: "Analyzing")
            case .uploading(let p): String(localized: "Uploading \(Percent.string(p))")
            case .copyingFromICloud(let p): String(localized: "Copying from iCloud \(Percent.string(p))")
            case .waitingForNetwork(let reason): reason.message
            case .verifying: String(localized: "Verifying")
            case .shrinking(let p): String(localized: "Making a smaller copy \(Percent.string(p))")
            case .moved: String(localized: "Moved")
            case .keptOnPhone: String(localized: "Uploaded · kept on phone")
            case .failed(let message): message
            case .cancelled: String(localized: "Cancelled")
            }
        }
    }

    struct Job: Identifiable {
        let video: VideoAsset
        var destination: Destination = .automatic
        var deleteAfterMove = false
        /// Keep a smaller copy on the iPhone in the original's place, made with this preset.
        var shrinkPreset: ShrinkPreset?
        /// The smaller copy's size, once it's saved.
        var copyBytes: Int64?
        var state: JobState = .waiting
        var account: AccountKey?
        var uploadedBytes: Int64 = 0
        /// Allowed to upload over mobile data even with "Upload on Wi-Fi only" on.
        var usesMobileData = false
        /// The upload reads straight from a download from iCloud Photos.
        var isStreamingFromICloud = false
        var id: String { video.id }

        /// Only in iCloud Photos: archived (copied) without deleting it or making a smaller copy.
        var isArchive: Bool { !video.isLocallyAvailable }
    }

    struct Summary: Equatable {
        var movedCount = 0
        var keptCount = 0
        var failedCount = 0
        var freedBytes: Int64 = 0
        var deletedFromPhone = false
        var deletionDeclined = false
        /// Originals that have a smaller copy on the iPhone now.
        var copiesKept = 0
        /// Uploaded, but no smaller copy could be made, so the original stayed.
        var copiesNotMade = 0
        /// The cloud everything went to, when it was one.
        var destinationName: String?
        /// Moved videos that were only in iCloud Photos: copied, and left in Photos.
        var archivedCount = 0
    }

    private(set) var jobs: [Job] = []
    private(set) var isRunning = false
    private(set) var isWaitingToDelete = false
    private(set) var summary: Summary?
    private(set) var isPausedForLowPower = false

    @ObservationIgnored private let photos: PhotoLibraryService
    @ObservationIgnored private let accounts: AccountManager
    @ObservationIgnored private let insights: VideoInsightService
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let background: ContinuedProcessingCoordinator
    @ObservationIgnored private let network: NetworkMonitor
    @ObservationIgnored private let reviewPrompt: ReviewPromptTracker
    @ObservationIgnored private let labels: ShrinkLabels
    @ObservationIgnored private let encoder = VideoReencoder()
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var reportsBackgroundProgress = true
    /// Moves the user started are saved so they continue after the app is closed or restarted.
    /// Auto-move batches aren't saved: the next scheduled run picks them up again.
    @ObservationIgnored private var savesQueue = false
    @ObservationIgnored private var didRestoreQueue = false
    /// Background resume runs: videos cut off when iOS ends the run stay in the saved queue,
    /// and originals aren't deleted (iOS needs the user to confirm that in the app).
    @ObservationIgnored private var isBackgroundResume = false
    /// The batch should run as an iOS background move, but it hasn't been started yet.
    @ObservationIgnored private var wantsBackgroundTask = false

    init(photos: PhotoLibraryService, accounts: AccountManager, insights: VideoInsightService,
         settings: AppSettings, background: ContinuedProcessingCoordinator, network: NetworkMonitor,
         reviewPrompt: ReviewPromptTracker, labels: ShrinkLabels) {
        self.photos = photos
        self.accounts = accounts
        self.insights = insights
        self.settings = settings
        self.background = background
        self.network = network
        self.reviewPrompt = reviewPrompt
        self.labels = labels
    }

    /// The network problem holding back the current upload, if any (for banners on the progress screens).
    var networkWaitReason: NetworkWaitReason? {
        for job in jobs { if case .waitingForNetwork(let reason) = job.state { return reason } }
        return nil
    }

    var totalBytes: Int64 { jobs.reduce(0) { $0 + $1.video.sizeBytes } }
    var completedBytes: Int64 { jobs.reduce(0) { $0 + ($1.state.isFinished ? $1.video.sizeBytes : $1.uploadedBytes) } }
    var fractionCompleted: Double { totalBytes > 0 ? Double(completedBytes) / Double(totalBytes) : 0 }
    var finishedCount: Int { jobs.filter { $0.state.isFinished }.count }
    var hasActivity: Bool { isRunning || summary != nil }
    /// Some of what's moving is photos, so screens say "items" instead of "videos".
    var includesPhotos: Bool { jobs.contains(where: \.video.isPhoto) }

    // MARK: Control

    /// Starts a move, or adds the videos to the end of the one already running.
    /// Videos already in the current list are skipped.
    /// - Parameter keepingCopy: also make a smaller copy with this preset that stays on the iPhone; the
    ///   original is then deleted once it's verified in the cloud and the copy is saved.
    func start(_ videos: [VideoAsset], destination: Destination, deleteAfterMove: Bool,
               keepingCopy: ShrinkPreset? = nil, context: ModelContext) {
        if isRunning {
            let queued = Set(jobs.map(\.id))
            jobs += videos.filter { !queued.contains($0.id) }
                .map { Job(video: $0, destination: destination, deleteAfterMove: deleteAfterMove || keepingCopy != nil,
                           shrinkPreset: keepingCopy) }
            saveQueue()
            reportBackgroundProgress()
            return
        }
        guard !videos.isEmpty else { return }
        prepare(videos, destination: destination, deleteAfterMove: deleteAfterMove, keepingCopy: keepingCopy)
        savesQueue = true
        saveQueue()
        runTask = Task { [weak self] in
            await self?.run(showsSystemProgress: true, context: context)
        }
    }

    /// Runs a batch to completion and returns its summary. Used by auto-move rules in a background task,
    /// where originals are not deleted (that needs the user's confirmation in the foreground).
    func runToCompletion(_ videos: [VideoAsset], destination: Destination, context: ModelContext) async -> Summary? {
        guard !isRunning, !videos.isEmpty else { return nil }
        prepare(videos, destination: destination, deleteAfterMove: false)
        savesQueue = false
        let task = Task<Void, Never> { [weak self] in
            await self?.run(showsSystemProgress: false, context: context)
        }
        runTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        return summary
    }

    private func prepare(_ videos: [VideoAsset], destination: Destination, deleteAfterMove: Bool, keepingCopy: ShrinkPreset? = nil) {
        jobs = videos.map { Job(video: $0, destination: destination, deleteAfterMove: deleteAfterMove || keepingCopy != nil,
                                shrinkPreset: keepingCopy) }
        summary = nil
        isRunning = true
    }

    /// Deletes originals that are already verified in the cloud but still on the phone
    /// (from auto-move, or a move where deletion wasn't confirmed). One iOS confirmation for all.
    func freeUpVerifiedOriginals(context: ModelContext, onDevice videos: [VideoAsset]) async throws -> Int64 {
        let local = Dictionary(videos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let pending = ((try? context.fetch(FetchDescriptor<MovedVideo>())) ?? []).filter { $0.isPendingCleanup && local[$0.originalAssetIdentifier] != nil }
        guard !pending.isEmpty else { return 0 }
        let freed = pending.reduce(0) { total, entry in
            total + ((local[entry.originalAssetIdentifier]?.isLocallyAvailable ?? false) ? entry.sizeBytes : 0)
        }
        try await photos.deleteVideos(withIdentifiers: pending.map(\.originalAssetIdentifier))
        // An entry can be merged with its duplicate, or deleted on another device, while iOS asks to confirm.
        for entry in pending where entry.modelContext != nil { entry.deletedFromDevice = true }
        try context.save()
        return freed
    }

    func cancel() {
        runTask?.cancel()
    }

    @ObservationIgnored private var currentJob: (id: String, task: Task<Void, Error>)?
    @ObservationIgnored private var finishedEntry: MovedVideo?

    /// Cancels one video: stops it if it's uploading, or takes it out of the queue if it hasn't started.
    /// The rest of the move carries on.
    func cancel(jobID: String) {
        if let currentJob, currentJob.id == jobID {
            currentJob.task.cancel()
        } else if let index = jobs.firstIndex(where: { $0.id == jobID }), !jobs[index].state.isFinished {
            jobs[index].state = .cancelled
            saveQueue()
            reportBackgroundProgress()
        }
    }

    /// Cancels every video that hasn't finished. Videos already moved stay in the cloud.
    func cancelAll() {
        for index in jobs.indices where !jobs[index].state.isFinished && jobs[index].id != currentJob?.id {
            jobs[index].state = .cancelled
        }
        currentJob?.task.cancel()
        saveQueue()
    }

    // MARK: Saved queue

    private struct SavedJob: Codable {
        let assetID: String
        let account: AccountKey?
        let deleteAfterMove: Bool
        var usesMobileData: Bool? = nil
        var shrinkPreset: ShrinkPreset? = nil
    }

    private static let queueKey = "transfers.queue"

    /// Saves the videos that haven't finished yet. Called whenever the list or a video's outcome changes.
    private func saveQueue() {
        guard savesQueue else { return }
        let pending = jobs.filter { !$0.state.isFinished || (isBackgroundResume && $0.state == .cancelled) }.map {
            SavedJob(assetID: $0.id, account: $0.destination.preferredAccount, deleteAfterMove: $0.deleteAfterMove,
                     usesMobileData: $0.usesMobileData, shrinkPreset: $0.shrinkPreset)
        }
        if pending.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.queueKey)
        } else if let data = try? JSONEncoder().encode(pending) {
            UserDefaults.standard.set(data, forKey: Self.queueKey)
        }
    }

    /// After launch, continues a move that was still queued when the app closed. Videos no longer in the
    /// library, or already verified in the cloud, are skipped. Runs once, after the first library scan.
    func resumeSavedQueue(from library: [VideoAsset], context: ModelContext) {
        guard !didRestoreQueue, !isRunning else { return }
        didRestoreQueue = true
        let restored = savedJobs(in: library, context: context)
        UserDefaults.standard.removeObject(forKey: Self.queueKey)
        // Keep the saved order; videos with the same account and delete choice go in together.
        for job in restored {
            start([job.video], destination: job.destination, deleteAfterMove: job.deleteAfterMove,
                  keepingCopy: job.shrinkPreset, context: context)
            if job.usesMobileData, let index = jobs.firstIndex(where: { $0.id == job.id }) {
                jobs[index].usesMobileData = true
            }
        }
        saveQueue()
    }

    /// There are videos saved in the queue (for scheduling a background resume).
    var hasSavedQueue: Bool { UserDefaults.standard.data(forKey: Self.queueKey) != nil }

    /// The saved queue as jobs, without videos that left the library or are already verified in the cloud.
    private func savedJobs(in library: [VideoAsset], context: ModelContext) -> [Job] {
        guard let data = UserDefaults.standard.data(forKey: Self.queueKey),
              let saved = try? JSONDecoder().decode([SavedJob].self, from: data) else { return [] }
        let byID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let inCloud = Set(((try? context.fetch(FetchDescriptor<MovedVideo>())) ?? [])
            .filter(\.isVerified).map(\.originalAssetIdentifier))
        return saved.compactMap { job in
            guard let video = byID[job.assetID] ?? photos.movablePhoto(for: job.assetID), !inCloud.contains(job.assetID) else { return nil }
            let usesMobileData = job.usesMobileData ?? false
            if usesMobileData { NetworkPolicy.allowMobileData(for: [video.id]) }
            return Job(video: video, destination: job.account.map { .account($0) } ?? .automatic,
                       deleteAfterMove: job.deleteAfterMove, shrinkPreset: job.shrinkPreset, usesMobileData: usesMobileData)
        }
    }

    /// Continues the saved queue from iOS's background task while Offload isn't open. Skips the run when
    /// uploads can't start (e.g. "Upload on Wi-Fi only" on mobile data). If a move is already running
    /// (the app was only suspended), waits for it instead. Returns how many videos reached the cloud.
    func runSavedQueueInBackground(library: [VideoAsset], context: ModelContext) async -> Int {
        if isRunning {
            while isRunning && !Task.isCancelled { try? await Task.sleep(for: .seconds(1)) }
            return 0
        }
        guard canUploadNow else { return 0 }
        let restored = savedJobs(in: library, context: context)
        guard !restored.isEmpty else {
            UserDefaults.standard.removeObject(forKey: Self.queueKey)
            return 0
        }
        didRestoreQueue = true
        jobs = restored
        summary = nil
        isRunning = true
        savesQueue = true
        isBackgroundResume = true
        defer { isBackgroundResume = false }
        let task = Task<Void, Never> { [weak self] in
            await self?.run(showsSystemProgress: false, context: context)
        }
        runTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        return summary?.movedCount ?? 0
    }

    /// False while "Upload on Wi-Fi only" is on without Wi-Fi, or there's no connection.
    var canUploadNow: Bool { blockingReason() == nil }

    /// Starts iOS's background move once uploads can actually run. iOS only accepts it while the app is open.
    private func beginBackgroundTaskIfPossible() {
        guard wantsBackgroundTask, canUploadNow, UIApplication.shared.applicationState == .active else { return }
        wantsBackgroundTask = false
        let remaining = jobs.filter { !$0.state.isFinished }.count
        background.begin(title: includesPhotos ? String(localized: "Moving \(remaining) items") : String(localized: "Moving \(remaining) videos"), subtitle: String(localized: "Starting…")) { [weak self] in
            self?.backgroundTimeEnded()
        }
    }

    /// iOS ended the background task, usually because nothing moved for a while. When the move is waiting
    /// for Wi-Fi or a connection, keep it queued: it carries on when Offload is open and the network allows it.
    private func backgroundTimeEnded() {
        if blockingReason() != nil || networkWaitReason != nil { return }
        cancel()
    }

    /// Clears the finished batch from the screen.
    func dismiss() {
        guard !isRunning else { return }
        jobs = []
        summary = nil
    }

    // MARK: Batch

    private func run(showsSystemProgress: Bool, context: ModelContext) async {
        reportsBackgroundProgress = showsSystemProgress
        wantsBackgroundTask = showsSystemProgress
        // With "Upload on Wi-Fi only" and no Wi-Fi, don't start iOS's background move yet: nothing could upload,
        // and iOS would end it for making no progress. It starts once the connection allows uploads.
        beginBackgroundTaskIfPossible()
        // Videos already verified in the cloud are not uploaded again.
        let alreadyInCloud = Dictionary(
            ((try? context.fetch(FetchDescriptor<MovedVideo>())) ?? [])
                .filter { $0.isVerified && !$0.originalAssetIdentifier.isEmpty }
                .map { ($0.originalAssetIdentifier, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        let linked = (try? context.fetch(FetchDescriptor<LinkedAccount>())) ?? []
        let connected = linked.filter { accounts.isConnected($0) }
        await accounts.refreshAllQuotas(connected)
        let quotas = connected.map { ($0.accountKey, accounts.quota(for: $0)) }
        var allocator = StorageAllocator(
            freeBytes: Dictionary(
                quotas.compactMap { key, quota in quota.flatMap { $0.isFreeSpaceKnown ? (key, $0.freeBytes) : nil } },
                uniquingKeysWith: { first, _ in first }
            ),
            unknownSpace: Set(quotas.compactMap { key, quota in quota?.isFreeSpaceKnown == false ? key : nil })
        )

        let workDirectory = FileManager.default.temporaryDirectory.appending(path: "Transfers/\(UUID().uuidString)")
        var movedEntries: [MovedVideo] = []
        var entriesToDelete: [MovedVideo] = []
        var touchedAccounts: Set<AccountKey> = []
        var copiesNotMade = 0
        var result = Summary()

        // Videos can be added while this runs (`start` appends to `jobs`), so loop until none are left,
        // including ones added while waiting for the delete confirmation.
        var index = 0
        repeat {
        while index < jobs.count {
            defer { index += 1 }
            let preferred = jobs[index].destination.preferredAccount
            if Task.isCancelled {
                jobs[index].state = .cancelled
                continue
            }
            // Cancelled from the progress screen before its turn.
            if jobs[index].state.isFinished { continue }
            let video = jobs[index].video
            if let existing = alreadyInCloud[video.id] {
                jobs[index].account = existing.accountKey
                if jobs[index].shrinkPreset != nil && existing.shrunkCopyIdentifier.isEmpty && !existing.isArchiveCopy {
                    // Already safe in the cloud: only the smaller copy is left to make.
                    do {
                        try await keepCopyOfCloudVideo(video, entry: existing, at: index, workDirectory: workDirectory, context: context)
                    } catch is CancellationError {
                        jobs[index].state = .cancelled
                        continue
                    } catch {
                        jobs[index].state = .keptOnPhone(error.localizedDescription)
                        copiesNotMade += 1
                        continue
                    }
                }
                movedEntries.append(existing)
                if jobs[index].deleteAfterMove && !existing.isArchiveCopy { entriesToDelete.append(existing) }
                jobs[index].state = .moved
                continue
            }
            guard let key = allocator.allocate(sizeBytes: video.sizeBytes, preferred: preferred) else {
                jobs[index].state = .failed(connected.isEmpty ? "Connect a cloud account first." : CloudProviderError.notEnoughSpace.localizedDescription)
                continue
            }
            jobs[index].account = key
            // Its own task, so one video can be cancelled without stopping the rest.
            // (The result goes through `finishedEntry`: SwiftData models can't be returned across tasks.)
            finishedEntry = nil
            let jobTask = Task {
                // Tags this video's uploads, so a "use mobile data" choice for it reaches the HTTP layer.
                try await NetworkPolicy.$currentJobID.withValue(video.id) {
                    self.finishedEntry = try await self.move(video, at: index, to: key, workDirectory: workDirectory, context: context)
                }
            }
            currentJob = (video.id, jobTask)
            defer { currentJob = nil }
            do {
                try await withTaskCancellationHandler {
                    try await jobTask.value
                } onCancel: {
                    jobTask.cancel()
                }
                guard let entry = finishedEntry else { throw CancellationError() }
                touchedAccounts.insert(key)
                movedEntries.append(entry)
                // Archive copies (iCloud-only videos) are never deleted from Photos.
                if jobs[index].deleteAfterMove && !entry.isArchiveCopy { entriesToDelete.append(entry) }
                jobs[index].state = .moved
                reviewPrompt.recordSuccessfulUpload()
            } catch let error as CopyNotMade {
                touchedAccounts.insert(key)
                if let entry = finishedEntry { movedEntries.append(entry) }
                jobs[index].state = .keptOnPhone(error.localizedDescription)
                copiesNotMade += 1
                reviewPrompt.recordSuccessfulUpload()
            } catch let error as VerificationFailed {
                touchedAccounts.insert(key)
                jobs[index].state = .keptOnPhone(error.localizedDescription)
                // Cloud copy exists even when verification failed — counts as an upload.
                reviewPrompt.recordSuccessfulUpload()
            } catch is CancellationError {
                allocator.release(sizeBytes: video.sizeBytes, from: key)
                jobs[index].state = .cancelled
            } catch {
                allocator.release(sizeBytes: video.sizeBytes, from: key)
                jobs[index].state = Task.isCancelled || jobTask.isCancelled ? .cancelled : .failed(error.localizedDescription)
            }
            saveQueue()
            reportBackgroundProgress()
        }

        // One confirmation for the whole batch. Deleting needs the app on screen, so wait for the user.
        if !entriesToDelete.isEmpty && !Task.isCancelled && !isBackgroundResume {
            isWaitingToDelete = true
            background.update(fractionCompleted: 1, subtitle: String(localized: "Open Offload to finish"))
            while UIApplication.shared.applicationState != .active {
                try? await Task.sleep(for: .seconds(1))
            }
            do {
                try await photos.deleteVideos(withIdentifiers: entriesToDelete.map(\.originalAssetIdentifier))
                for entry in entriesToDelete { entry.deletedFromDevice = true }
                result.deletedFromPhone = true
                let localIDs = Set(jobs.filter { $0.video.isLocallyAvailable }.map(\.video.id))
                // A smaller copy took the original's place: only the difference is freed.
                let copyBytes = Dictionary(jobs.compactMap { job in job.copyBytes.map { (job.id, $0) } }, uniquingKeysWith: { first, _ in first })
                result.freedBytes += entriesToDelete.filter { localIDs.contains($0.originalAssetIdentifier) }
                    .reduce(0) { $0 + max(0, $1.sizeBytes - (copyBytes[$1.originalAssetIdentifier] ?? 0)) }
            } catch {
                result.deletionDeclined = true
            }
            entriesToDelete = []
            isWaitingToDelete = false
            try? context.save()
        }
        } while index < jobs.count
        try? FileManager.default.removeItem(at: workDirectory)

        result.movedCount = movedEntries.count
        result.archivedCount = movedEntries.filter(\.isArchiveCopy).count
        result.keptCount = jobs.filter(\.state.isKeptOnPhone).count - copiesNotMade
        result.copiesNotMade = copiesNotMade
        result.copiesKept = jobs.filter { $0.copyBytes != nil && $0.state == .moved }.count
        let destinations = Set(jobs.compactMap { $0.state == .moved ? $0.account?.provider : nil })
        if destinations.count == 1 { result.destinationName = destinations.first?.displayName }
        result.failedCount = jobs.filter(\.state.isFailed).count

        for key in touchedAccounts {
            try? await accounts.syncManifest(for: key, context: context)
        }
        await accounts.refreshAllQuotas(connected)
        try? context.save()

        summary = result
        isRunning = false
        wantsBackgroundTask = false
        for job in jobs { NetworkPolicy.forgetMobileData(for: job.id) }
        saveQueue()
        if showsSystemProgress { background.finish(success: result.failedCount == 0) }
    }

    // MARK: One video

    private func move(_ video: VideoAsset, at index: Int, to key: AccountKey, workDirectory: URL, context: ModelContext) async throws -> MovedVideo {
        let provider = try accounts.requireProvider(for: key)
        let checksumKind = provider.checksumKind
        let isArchive = jobs[index].isArchive
        let videoDirectory = workDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: videoDirectory) }

        // 1. Where the bytes come from. A video only in iCloud Photos streams from iCloud straight into the
        //    upload when PhotoKit reports its exact size; anything else is exported to a file first
        //    (which downloads it from iCloud if needed).
        jobs[index].state = .preparing(0)
        let streamSize = isArchive ? photos.exactOriginalSize(of: video) : nil
        var fileURL: URL?
        var hashTask: Task<String, Error>?
        defer { hashTask?.cancel() }
        if let streamSize {
            try Self.checkSpaceToStream(streamSize)
        } else {
            let exported = try await photos.exportOriginal(video, to: videoDirectory) { [weak self] fraction in
                Task { @MainActor in self?.setState(.preparing(fraction), at: index) }
            }
            try Task.checkCancellation()
            fileURL = exported
            // Hash while uploading; both read the same file.
            hashTask = Task.detached(priority: .utility) {
                try FileHasher.checksum(of: exported, kind: checksumKind)
            }
        }

        // 2. Analyze on-device: thumbnail, scene labels, place, title.
        jobs[index].state = .analyzing
        let thumbnail = await photos.catalogThumbnailJPEG(for: video.id)
        let insight = await insights.insight(
            thumbnailJPEG: thumbnail, latitude: video.latitude, longitude: video.longitude,
            date: video.creationDate, durationSeconds: video.durationSeconds,
            isScreenRecording: video.isScreenRecording, useAI: settings.useAppleIntelligence
        )

        // 3. Upload.
        let filename = CloudPaths.filename(title: insight.title, date: video.creationDate, originalFilename: video.filename)
        let metadata = UploadMetadata(
            folderPath: CloudPaths.folderPath(for: video.creationDate, isPhoto: video.isPhoto),
            filename: filename,
            mimeType: CloudPaths.mimeType(forFilename: filename),
            createdAt: video.creationDate,
            description: "Moved from \(UIDevice.current.model) by Offload. Original file: \(video.filename)"
        )
        var remote: RemoteFile
        let localSize: Int64
        let localChecksum: String
        if let fileURL, let hashTask {
            let source = try FileUploadSource(url: fileURL)
            localSize = source.size
            remote = try await uploadWhenConnected(size: localSize, metadata: metadata, provider: provider, at: index) { source }
            jobs[index].state = .verifying
            localChecksum = try await hashTask.value
        } else if let streamSize {
            // Each attempt (after a network failure, or if a provider asks for bytes already discarded)
            // starts a fresh download, because a stream can't go back.
            var spool: SegmentSpool?
            defer { spool?.close() }
            jobs[index].isStreamingFromICloud = true
            defer { if jobs.indices.contains(index) { jobs[index].isStreamingFromICloud = false } }
            localSize = streamSize
            remote = try await uploadWhenConnected(size: streamSize, metadata: metadata, provider: provider, at: index) {
                spool?.close()
                let opened = try self.photos.openICloudStream(
                    for: video, size: streamSize, checksumKind: checksumKind,
                    directory: videoDirectory.appending(path: "stream-\(UUID().uuidString)"))
                spool = opened
                return opened
            }
            jobs[index].state = .verifying
            guard let spool else { throw UploadSourceError.streamEnded }
            localChecksum = try await spool.checksum()
        } else {
            throw PhotoLibraryError.noVideoResource
        }

        // 4. Verify size and checksum.
        jobs[index].state = .verifying
        if remote.checksum.isEmpty {
            remote = (try? await provider.fileInfo(for: remote)) ?? remote
        }
        let checksumMatches = switch checksumKind {
        case .md5Hex: remote.checksum.lowercased() == localChecksum.lowercased()
        case .quickXorBase64: remote.checksum == localChecksum
        case .dropboxContentHash, .sha1Hex: remote.checksum.lowercased() == localChecksum.lowercased()
        }
        let verified = remote.sizeBytes == localSize && !remote.checksum.isEmpty && checksumMatches

        // 5. Record it in the catalog either way: the file is in the cloud.
        let entry = MovedVideo(
            originalFilename: video.filename,
            title: insight.title,
            placeName: insight.placeName,
            keywords: insight.keywords.joined(separator: " "),
            sizeBytes: localSize,
            durationSeconds: video.durationSeconds,
            pixelWidth: video.pixelWidth,
            pixelHeight: video.pixelHeight,
            createdAt: video.creationDate,
            location: video.location,
            originalAssetIdentifier: video.id,
            provider: key.provider,
            providerUserID: key.providerUserID,
            remoteFileID: remote.id,
            remotePath: remote.path,
            checksum: remote.checksum.isEmpty ? localChecksum : remote.checksum,
            thumbnailJPEG: thumbnail
        )
        entry.isVerified = verified
        entry.isArchiveCopy = isArchive
        entry.isPhoto = video.isPhoto
        context.insert(entry)
        try context.save()

        guard verified else { throw VerificationFailed(remoteSize: remote.sizeBytes, localSize: localSize) }

        // 6. Keep a smaller copy on the iPhone, from the same exported file. If it can't be made, the
        //    original stays: the video shouldn't disappear from Photos.
        if let preset = jobs[index].shrinkPreset, !isArchive, !video.isPhoto, let fileURL {
            do {
                try await keepCopy(of: video, from: fileURL, preset: preset, entry: entry, at: index,
                                   workDirectory: videoDirectory, context: context)
            } catch {
                // The upload counts: hand the entry back to the batch, which keeps the original.
                finishedEntry = entry
                throw CopyNotMade(reason: error is CancellationError ? String(localized: "Cancelled before it was made") : error.localizedDescription)
            }
        }
        return entry
    }

    // MARK: Smaller copy

    /// Re-encodes the exported original, checks the copy, saves it to Photos and links it to the catalog entry.
    private func keepCopy(of video: VideoAsset, from fileURL: URL, preset: ShrinkPreset, entry: MovedVideo,
                          at index: Int, workDirectory: URL, context: ModelContext) async throws {
        if let reason = ShrinkEligibility.reason(for: video) { throw CopyReason(message: reason) }
        jobs[index].state = .shrinking(0)
        let destination = workDirectory.appending(path: "copy-\(UUID().uuidString).mov")
        let output = try await encoder.reencode(
            source: fileURL, to: destination, preset: preset,
            shouldPause: { ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical }
        ) { [weak self] fraction in
            self?.setState(.shrinking(fraction), at: index)
        }
        try Task.checkCancellation()
        ShrinkCalibration.recordResult(output.estimate, actualBytes: output.bytes, defaults: SharedContainer.defaults)
        let copyID = try await photos.saveShrunkCopy(fileURL: output.url, of: video)
        labels.record(copyID: copyID, preset: preset)
        jobs[index].copyBytes = output.bytes
        entry.shrunkCopyIdentifier = copyID
        try? context.save()
    }

    /// For a video already verified in the cloud: export it again and make the copy.
    private func keepCopyOfCloudVideo(_ video: VideoAsset, entry: MovedVideo, at index: Int, workDirectory: URL,
                                      context: ModelContext) async throws {
        guard let preset = jobs[index].shrinkPreset else { return }
        jobs[index].state = .preparing(0)
        let directory = workDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = try await photos.exportOriginal(video, to: directory) { [weak self] fraction in
            Task { @MainActor in self?.setState(.preparing(fraction), at: index) }
        }
        try Task.checkCancellation()
        try await keepCopy(of: video, from: fileURL, preset: preset, entry: entry, at: index,
                           workDirectory: directory, context: context)
    }

    // MARK: Network

    /// Uploads once the connection allows it, and retries after network failures, showing the reason meanwhile.
    /// A retry starts a new upload session from a new source (`makeSource`), so its progress starts again from 0.
    private func uploadWhenConnected(size: Int64, metadata: UploadMetadata, provider: CloudProvider, at index: Int,
                                     makeSource: () async throws -> UploadSource) async throws -> RemoteFile {
        var failures = 0
        var restartedStream = false
        while true {
            while let reason = blockingReason() {
                setWaiting(reason, at: index)
                try await Task.sleep(for: .seconds(1))
            }
            beginBackgroundTaskIfPossible()
            jobs[index].uploadedBytes = 0
            jobs[index].state = progressState(0, at: index)
            let watcher = Task { [weak self] in await self?.watchUpload(at: index, size: size) }
            do {
                let source = try await makeSource()
                let remote = try await provider.upload(source: source, metadata: metadata) { [weak self] sent in
                    self?.setUploaded(sent, of: size, at: index)
                }
                watcher.cancel()
                return remote
            } catch UploadSourceError.cannotRewind where !restartedStream && !Task.isCancelled {
                // The provider asked for bytes the stream had already let go of: start once more from the beginning.
                watcher.cancel()
                restartedStream = true
            } catch {
                watcher.cancel()
                guard !Task.isCancelled, let reason = networkReason(for: error) else { throw error }
                jobs[index].uploadedBytes = 0
                setWaiting(reason, at: index)
                if !reason.isBlocking {
                    failures += 1
                    guard failures <= 20 else { throw error }
                    try await Task.sleep(for: .seconds(min(30, 5 * failures)))
                }
            }
        }
    }

    /// Streaming needs room for what's downloaded but not yet uploaded: up to the whole video if the upload
    /// falls behind (PhotoKit can't be slowed down).
    private static func checkSpaceToStream(_ size: Int64) throws {
        let free = DeviceStorage.current().availableBytes
        guard free <= 0 || free >= size + ArchiveSpace.reserveBytes else { throw ArchiveSpace(neededBytes: size) }
    }

    /// A reason the upload can't start on the current connection, for the video uploading now
    /// (or the next one). Videos the user allowed on mobile data aren't held back by Wi-Fi only.
    private func blockingReason() -> NetworkWaitReason? {
        switch network.connection {
        case .offline(let cellularDenied): return cellularDenied ? .cellularDenied : .offline
        case .cellular:
            if NetworkPolicy.allowsCellular { return nil }
            let jobID = currentJob?.id ?? jobs.first { !$0.state.isFinished }?.id
            return jobID.map(NetworkPolicy.isMobileDataAllowed(for:)) == true ? nil : .wifiOnly
        case .wifi, .wired: return nil
        }
    }

    /// "Upload with Mobile Data" on the progress screen: the videos listed right now may use mobile data.
    /// Videos added later still follow "Upload on Wi-Fi only".
    func allowMobileDataForListedVideos() {
        let ids = jobs.filter { !$0.state.isFinished }.map(\.id)
        NetworkPolicy.allowMobileData(for: ids)
        for index in jobs.indices where ids.contains(jobs[index].id) { jobs[index].usesMobileData = true }
        saveQueue()
    }

    /// Maps a failed upload to a connection problem, or nil when the error isn't about the network.
    private func networkReason(for error: Error) -> NetworkWaitReason? {
        if error is WiFiRequiredError { return .wifiOnly }
        guard let urlError = error as? URLError else { return nil }
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost,
             .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff, .secureConnectionFailed:
            if urlError.networkUnavailableReason == .cellular { return .wifiOnly }
            if let reason = blockingReason() { return reason }
            if urlError.code == .dataNotAllowed { return .cellularDenied }
            return network.connection == .cellular ? .cellularNotReachingInternet : .wifiNotReachingInternet
        default:
            return nil
        }
    }

    /// While an upload runs, shows when the connection drops or no bytes have gone through for a while.
    private func watchUpload(at index: Int, size: Int64) async {
        var lastBytes: Int64 = -1
        var lastChange = ContinuousClock.now
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, jobs.indices.contains(index) else { return }
            let bytes = jobs[index].uploadedBytes
            if bytes != lastBytes { lastBytes = bytes; lastChange = .now }
            let stalled = ContinuousClock.now - lastChange > .seconds(20)
            switch jobs[index].state {
            case .uploading, .copyingFromICloud, .waitingForNetwork:
                if let reason = blockingReason() ?? (stalled ? .slowConnection : nil) {
                    setWaiting(reason, at: index)
                } else {
                    jobs[index].state = progressState(size > 0 ? Double(bytes) / Double(size) : 0, at: index)
                }
            default:
                return
            }
        }
    }

    private func setWaiting(_ reason: NetworkWaitReason, at index: Int) {
        guard jobs.indices.contains(index), jobs[index].state != .waitingForNetwork(reason) else { return }
        jobs[index].state = .waitingForNetwork(reason)
        if reason.isBlocking { askForReminderPermissionOnce() }
        if reportsBackgroundProgress {
            background.update(fractionCompleted: fractionCompleted, subtitle: reason.message)
        }
    }

    // MARK: Reminder

    @ObservationIgnored private var didAskForReminderPermission = false

    /// The first time a move has to wait for Wi-Fi or a connection, asks to send notifications,
    /// so Offload can remind the user when they leave the app. iOS only shows the question once.
    private func askForReminderPermissionOnce() {
        guard !didAskForReminderPermission, UIApplication.shared.applicationState == .active else { return }
        didAskForReminderPermission = true
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    private static let reminderID = "queue.waiting"

    /// Called when the user leaves the app: if videos are waiting for Wi-Fi or a connection, says so.
    func remindIfWaiting() {
        guard isRunning, let reason = blockingReason() ?? networkWaitReason.flatMap({ $0.isBlocking ? $0 : nil }) else { return }
        let count = jobs.filter { !$0.state.isFinished }.count
        guard count > 0 else { return }
        let content = UNMutableNotificationContent()
        switch reason {
        case .wifiOnly, .cellularDenied:
            content.title = includesPhotos ? String(localized: "\(count) items waiting for Wi-Fi") : String(localized: "\(count) videos waiting for Wi-Fi")
            content.body = String(localized: "Open Offload when you're on Wi-Fi to finish uploading.")
        default:
            content.title = includesPhotos ? String(localized: "\(count) items waiting for a connection") : String(localized: "\(count) videos waiting for a connection")
            content.body = String(localized: "Open Offload when you're back online to finish uploading.")
        }
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
        Task {
            try? await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: Self.reminderID, content: content, trigger: trigger))
        }
    }

    /// Called when the app opens: the reminder is no longer needed.
    func clearReminder() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.reminderID])
        center.removeDeliveredNotifications(withIdentifiers: [Self.reminderID])
    }

    // MARK: Progress

    /// "Uploading" or, for a video streaming from iCloud, "Copying from iCloud".
    private func progressState(_ fraction: Double, at index: Int) -> JobState {
        jobs.indices.contains(index) && jobs[index].isStreamingFromICloud ? .copyingFromICloud(fraction) : .uploading(fraction)
    }

    private func setState(_ state: JobState, at index: Int) {
        guard jobs.indices.contains(index), !jobs[index].state.isFinished else { return }
        jobs[index].state = state
    }

    private func setUploaded(_ bytes: Int64, of total: Int64, at index: Int) {
        guard jobs.indices.contains(index) else { return }
        jobs[index].uploadedBytes = bytes
        jobs[index].state = progressState(total > 0 ? Double(bytes) / Double(total) : 1, at: index)
        isPausedForLowPower = TransferThrottle.shouldPause
        reportBackgroundProgress()
    }

    private func reportBackgroundProgress() {
        guard reportsBackgroundProgress else { return }
        let subtitle = String(localized: "\(finishedCount) of \(jobs.count) · \(ByteFormatting.string(completedBytes)) of \(ByteFormatting.string(totalBytes))")
        background.update(fractionCompleted: fractionCompleted, subtitle: subtitle)
    }
}

/// Uploaded and verified, but the smaller copy couldn't be made, so the original stays on the iPhone.
struct CopyNotMade: LocalizedError {
    let reason: String
    var errorDescription: String? {
        String(localized: "Uploaded. No smaller copy (\(reason.trimmingCharacters(in: CharacterSet(charactersIn: ".")))), so the original was kept.")
    }
}

private struct CopyReason: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Not enough free space on the iPhone to stream a video from iCloud Photos.
struct ArchiveSpace: LocalizedError {
    /// Kept free on top of the video, so the phone never fills up completely.
    static let reserveBytes: Int64 = 200 * 1024 * 1024
    let neededBytes: Int64
    var errorDescription: String? {
        String(localized: "Needs up to \(ByteFormatting.string(neededBytes)) free on your iPhone to copy from iCloud.")
    }
}

struct VerificationFailed: LocalizedError {
    let remoteSize: Int64
    let localSize: Int64
    var errorDescription: String? {
        String(localized: "The cloud copy couldn't be verified, so the original was kept on your iPhone.")
    }
}

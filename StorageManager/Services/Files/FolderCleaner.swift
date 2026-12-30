import Foundation
import Observation

/// Scans a folder the user picked in Files and deletes the files they choose. Access lasts while the screen
/// is open; nothing about the folder is saved.
@Observable
final class FolderCleaner {
    private(set) var folder: URL?
    private(set) var result: FolderScanResult?
    private(set) var isScanning = false
    /// Files compared so far, of `total` that share their size with another.
    private(set) var compared = 0
    private(set) var total = 0
    private(set) var errorMessage: String?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var hasAccess = false

    func open(_ url: URL) {
        close()
        folder = url
        hasAccess = url.startAccessingSecurityScopedResource()
        scan()
    }

    func scan() {
        guard let folder else { return }
        task?.cancel()
        isScanning = true
        errorMessage = nil
        compared = 0
        total = 0
        task = Task { [weak self] in
            let work = Task.detached(priority: .userInitiated) {
                try FolderScanner.scan(folder) { done, all in
                    Task { @MainActor in
                        self?.compared = done
                        self?.total = all
                    }
                }
            }
            do {
                let found = try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
                guard !Task.isCancelled else { return }
                self?.result = found
            } catch is CancellationError {
                return
            } catch {
                self?.errorMessage = error.localizedDescription
            }
            self?.isScanning = false
        }
    }

    /// Deletes for good (Files has no undo for this). Returns the files that went and what couldn't be deleted.
    func delete(_ files: [FoundFile]) async -> (deleted: Int, bytes: Int64, failed: Int) {
        let outcome = await Task.detached(priority: .userInitiated) { () -> (deleted: Int, bytes: Int64, failed: Int) in
            var deleted = 0, failed = 0
            var bytes: Int64 = 0
            for file in files {
                var coordinationError: NSError?
                var removed = false
                NSFileCoordinator().coordinate(writingItemAt: file.url, options: .forDeleting, error: &coordinationError) { url in
                    removed = (try? FileManager.default.removeItem(at: url)) != nil
                }
                if removed {
                    deleted += 1
                    bytes += file.bytes
                } else {
                    failed += 1
                }
            }
            return (deleted, bytes, failed)
        }.value
        scan()
        return outcome
    }

    func close() {
        task?.cancel()
        task = nil
        if hasAccess { folder?.stopAccessingSecurityScopedResource() }
        hasAccess = false
        folder = nil
        result = nil
        isScanning = false
    }
}

import Foundation
import Observation

/// Totals the Storage tab and its screens show, worked out off the main thread after each scan instead of on
/// every redraw.
@Observable
final class StorageSummaries {
    nonisolated struct Totals: Equatable, Sendable {
        var count = 0
        /// What acting on all of them frees.
        var bytes: Int64 = 0
    }

    private nonisolated struct Results: Sendable {
        var breakdown: StorageBreakdown
        var categories: [PhotoCategory: Totals]
        var oldScreenshots: Totals
        var camera: CameraUsage
    }

    /// Screenshots older than this are suggested for deleting.
    nonisolated static let oldScreenshotDays = 30

    private(set) var breakdown: StorageBreakdown?
    private(set) var categories: [PhotoCategory: Totals] = [:]
    private(set) var oldScreenshots = Totals()
    private(set) var camera: CameraUsage?
    /// Changes with every refresh, so screens know to filter their lists again.
    private(set) var revision = 0
    /// Photos verified in a cloud: not offered for moving again.
    private(set) var inCloud: Set<String> = []

    @ObservationIgnored private var generation = 0

    func refresh(device: DeviceStorage, videos: [VideoAsset], photos: [PhotoAsset], analyses: [String: PhotoAnalysis],
                 copies: Set<String>, inCloud: Set<String>) async {
        generation += 1
        let mine = generation
        let results = await Task.detached(priority: .userInitiated) {
            var categories: [PhotoCategory: Totals] = [:]
            var old = Totals()
            for photo in photos {
                for category in PhotoCategory.allCases
                where category.matches(photo, analysis: analyses[photo.id], copies: copies)
                    && !(category == .move && inCloud.contains(photo.id)) {
                    categories[category, default: Totals()].count += 1
                    categories[category, default: Totals()].bytes += category.savedBytes(photo)
                }
                if PhotoCategory.screenshots.matches(photo), photo.isOlder(thanDays: Self.oldScreenshotDays) {
                    old.count += 1
                    old.bytes += photo.sizeBytes
                }
            }
            return Results(breakdown: StorageBreakdown(device: device, videos: videos, photos: photos),
                           categories: categories, oldScreenshots: old, camera: CameraUsage(videos: videos))
        }.value
        // A newer refresh started meanwhile: its results win.
        guard mine == generation else { return }
        breakdown = results.breakdown
        categories = results.categories
        oldScreenshots = results.oldScreenshots
        camera = results.camera
        self.inCloud = inCloud
        revision += 1
    }
}

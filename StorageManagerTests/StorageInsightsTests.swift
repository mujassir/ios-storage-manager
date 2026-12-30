import Testing
import Foundation
import ImageIO
import UIKit
@testable import StorageManager

nonisolated private let day: TimeInterval = 86_400
nonisolated private let start = Date(timeIntervalSince1970: 1_700_000_000)

private func photo(_ id: String, size: Int64 = 3_000_000, still: Int64? = nil, width: Int = 4032, height: Int = 3024,
                   format: PhotoAsset.Format = .heic, name: String = "IMG_0001.HEIC", created: Date? = start,
                   latitude: Double? = 24.7, favorite: Bool = false, local: Bool = true) -> PhotoAsset {
    PhotoAsset(id: id, filename: name, format: format, sizeBytes: size, stillBytes: still ?? size, pixelWidth: width,
               pixelHeight: height, creationDate: created, modificationDate: created, latitude: latitude,
               longitude: latitude, isFavorite: favorite, isLocallyAvailable: local)
}

private func video(_ id: String, size: Int64 = 100_000_000, seconds: Double = 60, width: Int = 3840, height: Int = 2160,
                   created: Date? = start, local: Bool = true) -> VideoAsset {
    VideoAsset(id: id, filename: "\(id).mov", sizeBytes: size, durationSeconds: seconds, pixelWidth: width, pixelHeight: height,
               creationDate: created, latitude: nil, longitude: nil, isScreenRecording: false, isFavorite: false,
               isLocallyAvailable: local)
}

struct PhotoCategoryTests {
    @Test func screenshotsAndICloudOnlyPhotos() {
        var shot = photo("a", format: .png, latitude: nil)
        shot.isScreenshot = true
        #expect(PhotoCategory.screenshots.matches(shot))
        #expect(!PhotoCategory.saved.matches(shot))
        #expect(!PhotoCategory.move.matches(photo("b", local: false)))
    }

    @Test func burstsAreLeftToSimilarPhotos() {
        var burst = photo("a", size: 40_000_000, format: .raw)
        burst.burstID = "x"
        #expect(PhotoCategory.allCases.allSatisfy { !$0.matches(burst) })
    }

    @Test func livePhotosLoseOnlyTheMotionAndAreNeverMoved() {
        var live = photo("a", size: 5_000_000, still: 2_000_000)
        live.isLivePhoto = true
        #expect(PhotoCategory.live.matches(live))
        #expect(PhotoCategory.live.savedBytes(live) == 3_000_000)
        #expect(!PhotoCategory.move.matches(live))
        #expect(!PhotoCategory.shrinkable.matches(live))
        live.hasLiveEffect = true
        #expect(!PhotoCategory.live.matches(live))
    }

    @Test func rawPlusJPEGIsNeverSplit() {
        var pair = photo("a", size: 60_000_000, format: .raw)
        pair.hasSecondOriginal = true
        #expect(!PhotoCategory.move.matches(pair))
        #expect(!PhotoCategory.shrinkable.matches(pair))
    }

    @Test func savedImagesAreSmallWithoutAPlaceOrACameraName() {
        #expect(photo("a", width: 1200, height: 1600, format: .jpeg, name: "7F2C.jpg", latitude: nil).isSavedImage)
        #expect(photo("b", width: 1200, height: 1600, format: .jpeg, name: "IMG-20240101-WA0001.jpg", latitude: nil).isSavedImage)
        #expect(!photo("c", width: 1200, height: 1600, format: .jpeg, name: "IMG_1234.JPG", latitude: nil).isSavedImage)
        #expect(!photo("d", width: 1200, height: 1600, format: .jpeg, name: "7F2C.jpg").isSavedImage)
        #expect(!photo("e", format: .jpeg, name: "7F2C.jpg", latitude: nil).isSavedImage)
    }

    @Test func shrinkingIsOnlyOfferedWhenItSavesEnough() {
        #expect(PhotoCategory.shrinkable.matches(photo("raw", size: 40_000_000, format: .raw)))
        #expect(!PhotoCategory.shrinkable.matches(photo("heic", size: 2_500_000)))
        #expect(!PhotoCategory.shrinkable.matches(photo("copy", size: 40_000_000, format: .raw), copies: ["copy"]))
        #expect(!PhotoShrinkEstimate.isWorthIt(original: 1_500_000, copy: 600_000))
        #expect(!PhotoShrinkEstimate.isWorthIt(original: 10_000_000, copy: 8_000_000))
        #expect(PhotoShrinkEstimate.isWorthIt(original: 10_000_000, copy: 6_000_000))
    }

    @Test func smallerCapsTheResolutionAndKeepsTheShape() throws {
        #expect(PhotoShrinkPreset.highQuality.maxSide(width: 8064, height: 6048) == nil)
        #expect(PhotoShrinkPreset.smaller.maxSide(width: 4032, height: 3024) == nil)
        let side = try #require(PhotoShrinkPreset.smaller.maxSide(width: 8064, height: 6048))
        #expect((4020...4040).contains(side))
    }

    @Test func formatsFromTypeIdentifiers() {
        #expect(PhotoAsset.Format(typeIdentifier: "public.heic") == .heic)
        #expect(PhotoAsset.Format(typeIdentifier: "com.adobe.raw-image") == .raw)
        #expect(PhotoAsset.Format(typeIdentifier: "public.jpeg") == .jpeg)
        #expect(PhotoAsset.Format(typeIdentifier: "com.compuserve.gif") == .gif)
    }
}

struct SimilarPhotoTests {
    private func print(_ axis: Int, tilt: Float = 0) -> Data {
        var vector = [Float](repeating: 0, count: 16)
        vector[axis] = 1
        vector[(axis + 1) % 16] = tilt
        return CompactPrint.encode(vector)
    }

    private func analysis(_ print: Data, score: Double = 0, sharpness: Double = 100) -> PhotoAnalysis {
        var analysis = PhotoAnalysis(modificationDate: start)
        analysis.print = print
        analysis.aestheticScore = score
        analysis.sharpness = sharpness
        return analysis
    }

    @Test func compactPrintsKeepDistances() {
        #expect(CompactPrint.distance(print(0), print(0)) < 0.001)
        #expect(abs(CompactPrint.distance(print(0), print(5)) - 2.0.squareRoot()) < 0.001)
        #expect(CompactPrint.distance(print(0), print(0, tilt: 0.2)) < 0.25)
        #expect(CompactPrint.distance(print(0), Data([1])) == .infinity)
    }

    @Test func groupsShotsOfTheSameMomentAndKeepsTheBest() throws {
        let photos = [photo("a"), photo("b", created: start + 5), photo("c", created: start + 10), photo("late", created: start + 500)]
        let analyses = ["a": analysis(print(0)), "b": analysis(print(0, tilt: 0.1), score: 0.6),
                        "c": analysis(print(7)), "late": analysis(print(0))]
        let groups = SimilarPhotoGrouper.groups(in: photos, analyses: analyses)
        #expect(groups.count == 1)
        let group = try #require(groups.first)
        #expect(group.best.id == "b")
        #expect(group.idsToDelete(keeping: [group.best.id]) == ["a"])
    }

    @Test func aBurstAlwaysKeepsTheOnePhotosShows() throws {
        var photos = ["a", "b", "c"].map { photo($0) }
        for index in photos.indices { photos[index].burstID = "burst" }
        #expect(SimilarPhotoGrouper.groups(in: photos, analyses: [:]).isEmpty)
        photos[2].isBurstRepresentative = true
        let group = try #require(SimilarPhotoGrouper.groups(in: photos, analyses: ["a": analysis(print(0), score: 0.9)]).first)
        #expect(group.isBurst)
        #expect(group.best.id == "c")
    }

    @Test func blurNeedsBothSignals() {
        #expect(analysis(print(0), score: -0.5, sharpness: 10).isBlurry)
        #expect(!analysis(print(0), score: 0.5, sharpness: 10).isBlurry)
        #expect(!analysis(print(0), score: -0.5, sharpness: 500).isBlurry)
        #expect(!PhotoAnalysis().isBlurry)
    }

    @Test func sharpnessTellsEdgesFromFlat() {
        let flat = [UInt8](repeating: 128, count: 400)
        let edges = (0..<400).map { UInt8(($0 / 20 + $0 % 20) % 2 == 0 ? 0 : 255) }
        #expect(Sharpness.laplacianVariance(flat, width: 20, height: 20) == 0)
        #expect(Sharpness.laplacianVariance(edges, width: 20, height: 20) > 10_000)
    }
}

struct StorageHistoryTests {
    private func sample(day offset: Double, used: Int64, videos: Int64? = nil) -> StorageSample {
        var sample = StorageSample(date: start + offset * day, device: DeviceStorage(totalBytes: 100_000_000_000, availableBytes: 100_000_000_000 - used))
        if let videos { sample.parts = ["videos": videos, "other": used - videos] }
        return sample
    }

    @Test func breakdownAddsUpToTheUsedSpace() {
        var shot = photo("s", size: 1_000_000)
        shot.isScreenshot = true
        let breakdown = StorageBreakdown(device: DeviceStorage(totalBytes: 1_000_000_000, availableBytes: 400_000_000),
                                         videos: [video("v"), video("cloud", local: false)], photos: [photo("p"), shot])
        #expect(breakdown.parts.reduce(0) { $0 + $1.bytes } == 600_000_000)
        #expect(breakdown.bytes(.videos) == 100_000_000)
        #expect(breakdown.bytes(.screenshots) == 1_000_000)
        #expect(breakdown.iCloudOnlyBytes == 100_000_000)
    }

    @Test func keepsOneReadingADayAndItsDetails() {
        var history = StorageHistory()
        history.add(sample(day: 0, used: 10, videos: 4))
        history.add(sample(day: 0.01, used: 12))
        #expect(history.samples.count == 1)
        #expect(history.samples[0].usedBytes == 12)
        #expect(history.samples[0].parts?["videos"] == 4)
        for offset in 1...450 { history.add(sample(day: Double(offset), used: 10)) }
        #expect(history.samples.count == StorageHistory.maximumDays)
    }

    @Test func growthNeedsTwoWeeksAndPredictsWhenFull() throws {
        var history = StorageHistory()
        for offset in 0..<10 { history.add(sample(day: Double(offset), used: 50_000_000_000 + Int64(offset) * 500_000_000)) }
        #expect(history.growth(now: start + 10 * day) == nil)
        for offset in 10...20 { history.add(sample(day: Double(offset), used: 50_000_000_000 + Int64(offset) * 500_000_000)) }
        let growth = try #require(history.growth(now: start + 20 * day))
        #expect(abs(growth.bytesPerMonth - 15_000_000_000) < 1_000_000)
        #expect(growth.daysUntilFull == 80)
    }

    @Test func shrinkingStorageNeverFillsUp() throws {
        var history = StorageHistory()
        for offset in 0...20 { history.add(sample(day: Double(offset), used: 50_000_000_000 - Int64(offset) * 100_000_000)) }
        let growth = try #require(history.growth(now: start + 20 * day))
        #expect(growth.bytesPerMonth < 0)
        #expect(growth.daysUntilFull == nil)
    }

    @Test func recentChangeNamesWhatGrew() throws {
        var history = StorageHistory()
        history.add(sample(day: 0, used: 10_000, videos: 4_000))
        #expect(history.recentChange() == nil)
        history.add(sample(day: 7, used: 13_000, videos: 6_500))
        let change = try #require(history.recentChange())
        #expect(change == .init(bytes: 3_000, days: 7, main: .videos))
    }

    @Test func recentlyDeletedCountsForThirtyDays() {
        var log = RecentlyDeletedLog()
        log.add(bytes: 100, count: 1, at: start)
        log.add(bytes: 50, count: 1, at: start + 20 * day)
        #expect(log.waitingBytes(at: start + 29 * day) == 150)
        #expect(log.waitingBytes(at: start + 31 * day) == 50)
        log.clear()
        #expect(log.waitingBytes(at: start) == 0)
    }

    @Test func lowSpaceWarnsAtMostOnceAWeek() {
        #expect(LowSpace.shouldAlert(freeBytes: 1_000_000_000, limitGB: 2, lastAlert: nil, now: start))
        #expect(!LowSpace.shouldAlert(freeBytes: 1_000_000_000, limitGB: 0, lastAlert: nil, now: start))
        #expect(!LowSpace.shouldAlert(freeBytes: 3_000_000_000, limitGB: 2, lastAlert: nil, now: start))
        #expect(!LowSpace.shouldAlert(freeBytes: 1, limitGB: 2, lastAlert: start - 6 * day, now: start))
        #expect(LowSpace.shouldAlert(freeBytes: 1, limitGB: 2, lastAlert: start - 8 * day, now: start))
    }
}

struct CleanupPlanTests {
    @Test func takesTheSafestStepsUntilTheTargetIsReached() {
        let plan = CleanupPlan(targetBytes: 5_000_000_000, available: [
            .moveVideos: 20_000_000_000, .recentlyDeleted: 2_000_000_000, .shrinkVideos: 4_000_000_000, .livePhotos: 5_000_000,
        ])
        #expect(plan.steps.map(\.kind) == [.recentlyDeleted, .shrinkVideos])
        #expect(plan.more.map(\.kind) == [.moveVideos])
        #expect(plan.reachesTarget)
    }

    @Test func cameraTipComparesWith1080p() {
        let now = start + 10 * day
        let usage = CameraUsage(videos: [video("4k", size: 9_000_000_000, seconds: 1_500), video("old", created: start - 200 * day),
                                         video("hd", size: 300_000_000, width: 1920, height: 1080)], now: now)
        #expect(usage.bytesPerMonth == 3_100_000_000)
        #expect(usage.highResBytesPerMonth == 3_000_000_000)
        #expect(usage.savingPerMonth == 2_500_000_000)
        #expect(usage.isWorthATip)
    }

    @Test func groupsByMonthAlbumAndPlace() {
        let items = [MediaItem(video("v")), MediaItem(photo("p")), MediaItem(photo("later", created: start + 40 * day)),
                     MediaItem(photo("cloud", local: false))]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let years = MediaGrouper.years(items, calendar: calendar)
        #expect(years.map(\.year) == [2023])
        #expect(years[0].months.map(\.id) == ["2023-12", "2023-11"])
        #expect(years[0].months[1].items.map(\.id) == ["v", "p"])
        let albums = MediaGrouper.albums([("1", "Trip", ["p", "gone"]), ("2", "Empty", ["cloud"])], items: items)
        #expect(albums.map(\.title) == ["Trip"])
        var places = MediaGrouper.places(items)
        #expect(places.count == 1)
        #expect(MediaGrouper.mergedByTitle(places).isEmpty)
        places[0].title = "Riyadh"
        #expect(MediaGrouper.mergedByTitle(places).map(\.title) == ["Riyadh"])
    }
}

struct FolderScanTests {
    @Test func findsDuplicatesByContentAndKeepsTheOldest() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "scan-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appending(path: "sub"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let same = Data(repeating: 7, count: 200_000)
        try same.write(to: folder.appending(path: "first.bin"))
        try same.write(to: folder.appending(path: "sub/copy.bin"))
        try Data(repeating: 8, count: 200_000).write(to: folder.appending(path: "other.bin"))
        try FileManager.default.setAttributes([.modificationDate: start], ofItemAtPath: folder.appending(path: "first.bin").path)

        let result = try FolderScanner.scan(folder) { _, _ in }
        #expect(result.fileCount == 3)
        #expect(result.duplicates.count == 1)
        #expect(result.duplicates[0].kept.name == "first.bin")
        #expect(result.duplicates[0].extras.map(\.relativePath) == ["sub/copy.bin"])
        #expect(result.duplicates[0].savedBytes == 200_000)
    }

    @Test func largeAndOldFilesAreListedOnce() {
        func file(_ name: String, _ bytes: Int64, age: Double) -> FoundFile {
            FoundFile(url: URL(filePath: "/x/\(name)"), relativePath: name, bytes: bytes, modified: start - age * day)
        }
        let result = FolderScanResult(files: [file("big", 200_000_000, age: 500), file("old", 6_000_000, age: 500),
                                              file("new", 6_000_000, age: 5), file("tiny", 100, age: 500)], now: start)
        #expect(result.large.map(\.name) == ["big"])
        #expect(result.old.map(\.name) == ["old"])
    }
}

struct PhotoTransferTests {
    @Test func photosGetTheirOwnFolderAndType() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        #expect(CloudPaths.folderPath(for: start, isPhoto: true, calendar: calendar) == "Photos/2023/2023-11")
        #expect(CloudPaths.folderPath(for: nil, isPhoto: true) == "Photos/Undated")
        #expect(CloudPaths.folderPath(for: start, calendar: calendar) == "Videos/2023/2023-11")
        #expect(CloudPaths.mimeType(forFilename: "a.HEIC") == "image/heic")
        let asset = VideoAsset(photo: photo("p", size: 5, still: 3))
        #expect(asset.isPhoto && asset.sizeBytes == 3 && asset.durationSeconds == 0)
    }

    @Test func freeUpLink() {
        #expect(DeepLink(url: URL(string: "offload://freeup")!) == .freeUp)
        #expect(DeepLink.freeUp.tab == .storage)
    }

    /// Makes a detailed picture, shrinks it, and checks that the copy opens at the right size.
    @Test func smallerCopyHasTheRightSize() async throws {
        let format = await MainActor.run { () -> Data? in
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: CGSize(width: 5000, height: 3000), format: format).jpegData(withCompressionQuality: 0.95) { context in
                for index in 0..<200 {
                    UIColor(hue: CGFloat(index) / 200, saturation: 1, brightness: 1, alpha: 1).setFill()
                    context.fill(CGRect(x: index * 25, y: 0, width: 25, height: 3000))
                }
            }
        }
        let data = try #require(format)
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).heic")
        defer { try? FileManager.default.removeItem(at: url) }
        let bytes = try await PhotoEncoder.encode(data, preset: .smaller, to: url)
        #expect(bytes > 0)
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let size = try #require(PhotoEncoder.pixelSize(of: source))
        let side = try #require(PhotoShrinkPreset.smaller.maxSide(width: 5000, height: 3000))
        #expect(abs(size.width - side) <= 2)
        #expect(throws: PhotoEncoder.Failure.self) { try PhotoEncoder.check(url, expected: (5000, 3000), maxSide: nil) }
    }
}

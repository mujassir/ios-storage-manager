import Testing
import Foundation
@testable import StorageManager

struct ShrinkRecordTests {
    private let mb: Int64 = 1024 * 1024
    private let day = Date(timeIntervalSince1970: 1_700_000_000)

    private func video(_ id: String, sizeMB: Int64, seconds: Double = 60, date: Date?, lat: Double? = 51.5) -> VideoAsset {
        VideoAsset(id: id, filename: "IMG.MOV", sizeBytes: sizeMB * mb, durationSeconds: seconds, pixelWidth: 1920,
                   pixelHeight: 1080, creationDate: date, latitude: lat, longitude: lat.map { _ in -0.12 },
                   isScreenRecording: false, isFavorite: false, isLocallyAvailable: true)
    }

    /// A batch that iOS stops partway: saved copies keep their originals, the rest wait to be resumed.
    @Test func stoppedBatchKeepsCopiesAndUnfinishedVideos() {
        var record = ShrinkRecord()
        record.queue(["a", "b", "c"], preset: .smaller, deleteOriginals: true)
        record.saved(copyID: "a-copy", originalID: "a", preset: .smaller)
        record.stopped("b", reason: "Stopped before it was shrunk")

        #expect(record.originals == ["a-copy": "a"])
        #expect(record.copyPresets == ["a-copy": .smaller])
        #expect(record.unfinished.map(\.id) == ["b", "c"])
        #expect(record.unfinished.first?.reason == "Stopped before it was shrunk")
        #expect(record.unfinished.last?.reason == nil)
        #expect(record.unfinished.allSatisfy { $0.deleteOriginals })
    }

    @Test func queueingAgainClearsTheReasonWithoutDuplicates() {
        var record = ShrinkRecord()
        record.queue(["a"], preset: .highQuality, deleteOriginals: false)
        record.stopped("a", reason: "Failed")
        record.queue(["a"], preset: .highQuality, deleteOriginals: false)
        #expect(record.unfinished.count == 1)
        #expect(record.unfinished.first?.reason == nil)
    }

    @Test func deletedOriginalsAndMissingVideosAreForgotten() {
        var record = ShrinkRecord()
        record.saved(copyID: "a-copy", originalID: "a", preset: .smaller)
        record.saved(copyID: "b-copy", originalID: "b", preset: .smaller)
        record.saved(copyID: "c-copy", originalID: "c", preset: .smaller)
        record.queue(["d", "e"], preset: .smaller, deleteOriginals: true)

        record.originalsDeleted(["a"])
        #expect(Set(record.originals.keys) == ["b-copy", "c-copy"])

        // "c-copy" was deleted in Photos, and "e" too.
        record.prune(existing: ["b", "b-copy", "c", "d"])
        #expect(record.originals == ["b-copy": "b"])
        #expect(record.unfinished.map(\.id) == ["d"])
    }

    @Test func survivesSavingAndLoading() throws {
        let defaults = try #require(UserDefaults(suiteName: "ShrinkRecordTests.\(UUID().uuidString)"))
        var record = ShrinkRecord()
        record.saved(copyID: "a-copy", originalID: "a", preset: .highQuality)
        record.queue(["b"], preset: .smaller, deleteOriginals: true)
        record.save(to: defaults)
        #expect(ShrinkRecord.load(from: defaults) == record)
    }

    /// A recorded copy is paired with its original even when date, length and place don't line up.
    @Test func recordedCopyPairsWithoutMatchingMetadata() {
        let original = video("orig", sizeMB: 900, seconds: 60, date: day)
        // Different length and no place: the metadata match alone would miss it.
        let copy = video("copy", sizeMB: 100, seconds: 58, date: day.addingTimeInterval(5), lat: nil)
        let unmatched = ShrunkPairFinder.pairs(in: [original, copy], copyPresets: ["copy": .smaller])
        #expect(unmatched.isEmpty)

        let pairs = ShrunkPairFinder.pairs(in: [original, copy], copyPresets: ["copy": .smaller],
                                           knownOriginals: ["copy": "orig"])
        #expect(pairs.map(\.original.id) == ["orig"])
        #expect(pairs.first?.copies.map(\.id) == ["copy"])
    }

    /// Once the original is deleted, its copy isn't matched to some other video instead.
    @Test func recordedCopyWithDeletedOriginalIsNotRematched() {
        let lookalike = video("lookalike", sizeMB: 900, date: day)
        let copy = video("copy", sizeMB: 100, date: day)
        let pairs = ShrunkPairFinder.pairs(in: [lookalike, copy], copyPresets: ["copy": .smaller],
                                           knownOriginals: ["copy": "gone"])
        #expect(pairs.isEmpty)
    }

    /// A skipped video is noted with why, and forgotten when it's queued again or dismissed.
    @Test func skippedVideosKeepTheirReason() {
        var record = ShrinkRecord()
        record.queue(["a", "b"], preset: .smaller, deleteOriginals: true)
        record.skipped("a", reason: "Already efficient")
        #expect(record.skipped == [ShrinkRecord.Skipped(id: "a", reason: "Already efficient")])
        #expect(record.unfinished.map(\.id) == ["b"])
        record.queue(["a"], preset: .highQuality, deleteOriginals: true)
        #expect(record.skipped.isEmpty)
        record.skipped("a", reason: "Already efficient")
        record.forgetUnfinished()
        #expect(record.skipped.isEmpty && record.unfinished.isEmpty)
    }

    /// A record saved before skipped videos were noted still loads, with its copies.
    @Test func loadsARecordFromTheEarlierVersion() throws {
        let json = #"{"copies":{"c":{"originalID":"o","preset":"smaller"}},"unfinished":[]}"#
        let record = try JSONDecoder().decode(ShrinkRecord.self, from: Data(json.utf8))
        #expect(record.originals == ["c": "o"])
        #expect(record.skipped.isEmpty)
    }
}

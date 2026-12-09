import Testing
import Foundation
@testable import StorageManager

struct DuplicateTests {
    private func video(_ id: String, duration: Double = 30, width: Int = 1920, height: Int = 1080, size: Int64 = 100_000_000,
                       created: Date? = Date(timeIntervalSince1970: 1_700_000_000), favorite: Bool = false,
                       screenRecording: Bool = false) -> VideoAsset {
        VideoAsset(id: id, filename: "\(id).mov", sizeBytes: size, durationSeconds: duration, pixelWidth: width,
                   pixelHeight: height, creationDate: created, latitude: nil, longitude: nil,
                   isScreenRecording: screenRecording, isFavorite: favorite, isLocallyAvailable: true)
    }

    /// A unit vector pointing mostly along `axis`, nudged by `tilt` towards the next one.
    private func frame(_ axis: Int, tilt: Float = 0, dimension: Int = 16) -> [Float] {
        var vector = [Float](repeating: 0, count: dimension)
        vector[axis % dimension] = 1
        vector[(axis + 1) % dimension] = tilt
        return DuplicateGrouper.normalized(vector)
    }

    @Test func hashCandidatesShareLengthAndResolution() {
        let videos = [video("a"), video("b"), video("c", duration: 31), video("d", width: 1280, height: 720)]
        #expect(Set(DuplicateGrouper.hashCandidates(in: videos).map(\.id)) == ["a", "b"])
    }

    @Test func exactCopiesNeedTheSameHash() {
        let videos = [video("a"), video("b"), video("c")]
        let groups = DuplicateGrouper.groups(in: videos, hashes: ["a": "x", "b": "x", "c": "y"], prints: [:])
        #expect(groups.count == 1)
        #expect(groups[0].kind == .exact)
        #expect(Set(groups[0].videos.map(\.id)) == ["a", "b"])
    }

    @Test func lookAlikesAreGroupedAndOthersAreNot() {
        let videos = [video("a"), video("b", size: 80_000_000), video("c")]
        let prints: [String: [[Float]]] = [
            "a": [frame(0), frame(2), frame(4), frame(6)],
            "b": [frame(0, tilt: 0.05), frame(2, tilt: 0.05), frame(4), frame(6)],
            "c": [frame(8), frame(10), frame(12), frame(14)],
        ]
        let groups = DuplicateGrouper.groups(in: videos, hashes: [:], prints: prints)
        #expect(groups.count == 1)
        #expect(groups[0].kind == .similar)
        #expect(groups[0].videos.map(\.id) == ["a", "b"])
        #expect(groups[0].savedBytes == 80_000_000)
    }

    /// A trimmed copy's frames all come from part of the original.
    @Test func trimmedCopyMatchesItsOriginal() {
        let original = video("original", duration: 120)
        let trimmed = video("trimmed", duration: 20, size: 20_000_000)
        let prints: [String: [[Float]]] = [
            "original": [frame(0), frame(2), frame(4), frame(6)],
            "trimmed": [frame(2), frame(2, tilt: 0.02), frame(4, tilt: 0.02), frame(4)],
        ]
        let groups = DuplicateGrouper.groups(in: [trimmed, original], hashes: [:], prints: prints)
        #expect(groups.count == 1)
        #expect(groups[0].best.id == "original")
    }

    @Test func screenRecordingsOnlyCountAsExactCopies() {
        let videos = [video("a", screenRecording: true), video("b", size: 90_000_000, screenRecording: true)]
        let prints: [String: [[Float]]] = ["a": [frame(0)], "b": [frame(0)]]
        #expect(DuplicateGrouper.groups(in: videos, hashes: [:], prints: prints).isEmpty)
        #expect(DuplicateGrouper.groups(in: videos, hashes: ["a": "x", "b": "x"], prints: prints).count == 1)
    }

    @Test func portraitAndLandscapeDontMatch() {
        let videos = [video("a"), video("b", width: 1080, height: 1920)]
        let prints: [String: [[Float]]] = ["a": [frame(0)], "b": [frame(0)]]
        #expect(DuplicateGrouper.groups(in: videos, hashes: [:], prints: prints).isEmpty)
    }

    /// An exact copy that also looks like a third video ends up in one group with it, so one video is kept.
    @Test func eachVideoIsInOneGroup() {
        let videos = [video("a"), video("b"), video("c", width: 3840, height: 2160)]
        let prints: [String: [[Float]]] = ["a": [frame(0)], "b": [frame(0)], "c": [frame(0, tilt: 0.01)]]
        let groups = DuplicateGrouper.groups(in: videos, hashes: ["a": "x", "b": "x"], prints: prints)
        #expect(groups.count == 1)
        #expect(groups[0].kind == .similar)
        #expect(groups[0].best.id == "c")
        #expect(Set(groups[0].idsToDelete(keeping: "c")) == ["a", "b"])
    }

    @Test func keepBestPrefersResolutionThenLengthThenSizeThenFavoriteThenOldest() {
        let early = Date(timeIntervalSince1970: 1_000)
        let late = Date(timeIntervalSince1970: 2_000)
        #expect(DuplicateGrouper.betterFirst(video("4k", width: 3840, height: 2160, size: 1), video("hd")))
        #expect(DuplicateGrouper.betterFirst(video("long", duration: 60, size: 1), video("short", duration: 30)))
        #expect(DuplicateGrouper.betterFirst(video("big", size: 200), video("small", size: 100)))
        #expect(DuplicateGrouper.betterFirst(video("fav", favorite: true), video("plain")))
        #expect(DuplicateGrouper.betterFirst(video("old", created: early), video("new", created: late)))
    }

    @Test func featurePrintBytesRoundTrip() {
        let floats: [Float] = [0.25, -1, 3.5]
        #expect(DuplicateGrouper.floats(from: DuplicateGrouper.data(from: floats)) == floats)
    }
}

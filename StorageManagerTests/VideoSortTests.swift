import Testing
import Foundation
@testable import StorageManager

struct VideoSortTests {
    private func video(_ id: String, mb: Int64, seconds: Double = 10, daysOld: Int?) -> VideoAsset {
        VideoAsset(
            id: id, filename: "IMG.MOV", sizeBytes: mb * 1024 * 1024, durationSeconds: seconds,
            pixelWidth: 1920, pixelHeight: 1080,
            creationDate: daysOld.map { Date(timeIntervalSince1970: 1_800_000_000 - Double($0) * 86_400) },
            latitude: nil, longitude: nil, isScreenRecording: false, isFavorite: false,
            isLocallyAvailable: true, isHighFrameRate: false, isCinematic: false
        )
    }

    private var videos: [VideoAsset] {
        [video("a", mb: 100, seconds: 30, daysOld: 5),
         video("b", mb: 300, seconds: 10, daysOld: 50),
         video("c", mb: 200, seconds: 60, daysOld: nil)]
    }

    @Test func bySize() {
        #expect(VideoSort.largest.sorted(videos).map(\.id) == ["b", "c", "a"])
        #expect(VideoSort.smallest.sorted(videos).map(\.id) == ["a", "c", "b"])
    }

    @Test func byDateWithUndatedLast() {
        #expect(VideoSort.newest.sorted(videos).map(\.id) == ["a", "b", "c"])
        #expect(VideoSort.oldest.sorted(videos).map(\.id) == ["b", "a", "c"])
    }

    @Test func byLength() {
        #expect(VideoSort.longest.sorted(videos).map(\.id) == ["c", "a", "b"])
    }
}

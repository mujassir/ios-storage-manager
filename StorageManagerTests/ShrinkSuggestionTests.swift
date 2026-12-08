import Testing
import Foundation
@testable import StorageManager

struct ShrinkSuggestionTests {
    private let mb: Int64 = 1024 * 1024

    private func video(_ id: String, sizeMB: Int64, seconds: Double = 700, local: Bool = true,
                       slowMotion: Bool = false, daysOld: Int = 400) -> VideoAsset {
        VideoAsset(
            id: id, filename: "IMG.MOV", sizeBytes: sizeMB * mb, durationSeconds: seconds,
            pixelWidth: 3840, pixelHeight: 2160,
            creationDate: Calendar.current.date(byAdding: .day, value: -daysOld, to: .now),
            latitude: nil, longitude: nil, isScreenRecording: false, isFavorite: false,
            isLocallyAvailable: local, isHighFrameRate: slowMotion
        )
    }

    @Test func picksBiggestSavingsAndLeavesOutTheRest() {
        let library = [
            video("a", sizeMB: 1_500), video("b", sizeMB: 3_000), video("copy", sizeMB: 2_000),
            video("cloud", sizeMB: 4_000, local: false), video("slowmo", sizeMB: 2_000, slowMotion: true),
            video("efficient", sizeMB: 1_000, seconds: 1_200), video("busy", sizeMB: 2_500),
        ]
        let suggestion = ShrinkSuggestion(videos: library, criteria: .card, copyPresets: ["copy": .highQuality],
                                          excluding: ["busy"])
        #expect(suggestion.videos.map(\.id) == ["b", "a"])
        #expect(suggestion.isWorthACard)
        #expect(suggestion.title.hasPrefix("Shrink 2 large videos, save about"))
    }

    @Test func smallSavingHasNoCard() {
        let suggestion = ShrinkSuggestion(videos: [video("a", sizeMB: 300, seconds: 100)], criteria: .card, copyPresets: [:])
        #expect(!suggestion.isWorthACard)
    }

    @Test func criteriaLimitSizeAgeAndCount() {
        let library = [video("big", sizeMB: 3_000), video("new", sizeMB: 2_500, daysOld: 3), video("mid", sizeMB: 1_200)]
        let criteria = ShrinkCriteria(preset: .smaller, minimumSizeMB: 1_000, olderThanDays: 30, maximumCount: 1)
        #expect(ShrinkSuggestion(videos: library, criteria: criteria, copyPresets: [:]).videos.map(\.id) == ["big"])
    }

    @Test func linkRoundTrips() throws {
        let criteria = ShrinkCriteria(preset: .smaller, minimumSizeMB: 500, olderThanDays: 30, maximumCount: 20)
        let link = try #require(DeepLink(url: criteria.url))
        #expect(link == .shrink(criteria))
        #expect(link.tab == .storage)
        #expect(DeepLink(url: URL(string: "offload://shrink")!) == .shrink(.card))
    }
}

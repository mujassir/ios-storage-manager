import Testing
import Foundation
@testable import StorageManager

struct ShrunkPairTests {
    private let mb: Int64 = 1024 * 1024
    private let day = Date(timeIntervalSince1970: 1_700_000_000)

    private func video(_ id: String, sizeMB: Int64, seconds: Double = 60, date: Date?, lat: Double? = 51.5, lon: Double? = -0.12) -> VideoAsset {
        VideoAsset(id: id, filename: "IMG.MOV", sizeBytes: sizeMB * mb, durationSeconds: seconds, pixelWidth: 3840,
                   pixelHeight: 2160, creationDate: date, latitude: lat, longitude: lon, isScreenRecording: false,
                   isFavorite: false, isLocallyAvailable: true)
    }

    @Test func pairsCopyWithItsOriginal() {
        let original = video("orig", sizeMB: 900, date: day)
        let copy = video("copy", sizeMB: 400, seconds: 59.8, date: day)
        let other = video("other", sizeMB: 900, date: day.addingTimeInterval(3600))
        let pairs = ShrunkPairFinder.pairs(in: [original, copy, other], copyPresets: ["copy": .highQuality])
        #expect(pairs.map(\.original.id) == ["orig"])
        #expect(pairs.first?.copy.id == "copy")
        #expect(pairs.first?.savedBytes == 500 * mb)
    }

    @Test func needsSameLengthPlaceAndBiggerOriginal() {
        let copy = video("copy", sizeMB: 400, date: day)
        #expect(!ShrunkPairFinder.isOriginal(video("long", sizeMB: 900, seconds: 120, date: day), of: copy))
        #expect(!ShrunkPairFinder.isOriginal(video("far", sizeMB: 900, date: day, lat: 48.85, lon: 2.35), of: copy))
        #expect(!ShrunkPairFinder.isOriginal(video("noplace", sizeMB: 900, date: day, lat: nil, lon: nil), of: copy))
        #expect(!ShrunkPairFinder.isOriginal(video("smaller", sizeMB: 300, date: day), of: copy))
        #expect(!ShrunkPairFinder.isOriginal(video("undated", sizeMB: 900, date: nil), of: copy))
    }

    @Test func eachOriginalPairsOnceAndCopiesAreNeverOriginals() {
        let original = video("orig", sizeMB: 900, date: day)
        let highQuality = video("hq", sizeMB: 500, date: day)
        let smaller = video("small", sizeMB: 200, date: day)
        let pairs = ShrunkPairFinder.pairs(in: [original, highQuality, smaller],
                                           copyPresets: ["hq": .highQuality, "small": .smaller])
        #expect(pairs.count == 1)
        #expect(pairs.first?.original.id == "orig")
    }
}

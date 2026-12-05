import Testing
import Foundation
@testable import StorageManager

struct AutoShrinkRuleTests {
    private let mb: Int64 = 1024 * 1024
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func video(id: String = UUID().uuidString, sizeMB: Int64 = 2_000, seconds: Double = 700,
                       daysOld: Int = 60, favorite: Bool = false, local: Bool = true,
                       slowMotion: Bool = false, cinematic: Bool = false) -> VideoAsset {
        VideoAsset(
            id: id, filename: "IMG.MOV", sizeBytes: sizeMB * mb, durationSeconds: seconds,
            pixelWidth: 3840, pixelHeight: 2160,
            creationDate: Calendar.current.date(byAdding: .day, value: -daysOld, to: now),
            latitude: nil, longitude: nil, isScreenRecording: false, isFavorite: favorite,
            isLocallyAvailable: local, isHighFrameRate: slowMotion, isCinematic: cinematic
        )
    }

    private var rule: AutoShrinkRule {
        var rule = AutoShrinkRule()
        rule.isEnabled = true
        return rule
    }

    @Test func offByDefault() {
        #expect(!AutoShrinkRule().isEnabled)
        #expect(!AutoShrinkRule().matches(video(), now: now))
    }

    @Test func matchesLargeOldLocalVideo() {
        #expect(rule.matches(video(), now: now))
    }

    @Test func skipsWhatItShould() {
        #expect(!rule.matches(video(favorite: true), now: now))
        #expect(!rule.matches(video(local: false), now: now))
        #expect(!rule.matches(video(slowMotion: true), now: now))
        #expect(!rule.matches(video(cinematic: true), now: now))
        #expect(!rule.matches(video(sizeMB: 200), now: now))
        #expect(!rule.matches(video(daysOld: 5), now: now))

        var favorites = rule
        favorites.skipFavorites = false
        #expect(favorites.matches(video(favorite: true), now: now))
    }

    @Test func planSkipsCopiesWaitingAndEfficientVideos() {
        let big = video(id: "big", sizeMB: 3_000)
        let medium = video(id: "medium", sizeMB: 1_500)
        // A copy of some other video (a different length), so it isn't taken for a copy of these.
        let copy = video(id: "copy", seconds: 300)
        let waiting = video(id: "waiting")
        // 1 GB over 20 minutes is already below High Quality's 4K rate.
        let efficient = video(id: "efficient", sizeMB: 1_000, seconds: 1_200)
        let plan = rule.plan([medium, copy, waiting, efficient, big], copyPresets: ["copy": .highQuality],
                             excluding: ["waiting"], now: now)
        #expect(plan.map(\.id) == ["big", "medium"])
    }

    @Test func highQualityCopyCanGoToSmaller() {
        var smaller = rule
        smaller.preset = .smaller
        let plan = smaller.plan([video(id: "copy")], copyPresets: ["copy": .highQuality], excluding: [], now: now)
        #expect(plan.map(\.id) == ["copy"])
    }

    @Test func notificationWaitsForMorning() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let night = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 3, minute: 20))!
        let components = OvernightNotificationTime.deliveryComponents(finishedAt: night, calendar: calendar)
        #expect(components?.day == 5 && components?.hour == 8 && components?.minute == 0)

        let afternoon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 14))!
        #expect(OvernightNotificationTime.deliveryComponents(finishedAt: afternoon, calendar: calendar) == nil)
    }

    @Test func ruleRoundTrips() throws {
        var saved = rule
        saved.preset = .smaller
        saved.minimumSizeMB = 1024
        let data = try JSONEncoder().encode(saved)
        #expect(try JSONDecoder().decode(AutoShrinkRule.self, from: data) == saved)
    }
}

struct AutoShrinkExistingCopyTests {
    @Test func skipsOriginalsThatAlreadyHaveACopy() {
        let mb: Int64 = 1024 * 1024
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let date = now.addingTimeInterval(-60 * 86_400)
        func video(_ id: String, sizeMB: Int64) -> VideoAsset {
            VideoAsset(id: id, filename: "IMG.MOV", sizeBytes: sizeMB * mb, durationSeconds: 700,
                       pixelWidth: 3840, pixelHeight: 2160, creationDate: date, latitude: nil, longitude: nil,
                       isScreenRecording: false, isFavorite: false, isLocallyAvailable: true)
        }
        var rule = AutoShrinkRule()
        rule.isEnabled = true
        let original = video("orig", sizeMB: 2_000)
        let copy = video("copy", sizeMB: 700)
        #expect(rule.plan([original], copyPresets: [:], excluding: [], now: now).map(\.id) == ["orig"])
        #expect(rule.plan([original, copy], copyPresets: ["copy": .highQuality], excluding: [], now: now).isEmpty)
    }
}

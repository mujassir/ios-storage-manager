import Testing
import Foundation
@testable import StorageManager

struct ReviewPromptTests {
    private func tracker(
        defaults: UserDefaults = UserDefaults(suiteName: "review-prompt-tests-\(UUID().uuidString)")!,
        version: String = "1.0"
    ) -> (ReviewPromptTracker, UserDefaults) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let tracker = ReviewPromptTracker(defaults: defaults, calendar: calendar, versionProvider: { version })
        return (tracker, defaults)
    }

    private func day(_ offset: Int) -> Date {
        Date(timeIntervalSince1970: 1_700_000_000).addingTimeInterval(TimeInterval(offset) * 86_400)
    }

    @Test func requiresMoreThanFiveActiveDaysAndUploads() {
        let (tracker, _) = tracker()
        for offset in 0..<6 { tracker.recordAppOpen(now: day(offset)) }
        #expect(tracker.activeDayCount == 6)
        #expect(!tracker.isEligible)
        #expect(!tracker.isPromptPending)

        for _ in 0..<5 { tracker.recordSuccessfulUpload() }
        #expect(tracker.successfulUploadCount == 5)
        #expect(!tracker.isEligible)
        #expect(!tracker.isPromptPending)

        tracker.recordSuccessfulUpload()
        #expect(tracker.successfulUploadCount == 6)
        #expect(tracker.isEligible)
        #expect(tracker.isPromptPending)
    }

    @Test func doesNotPromptOnOpenWhenDaysCatchUpAfterUploads() {
        let (tracker, _) = tracker()
        for _ in 0..<6 { tracker.recordSuccessfulUpload() }
        for offset in 0..<5 { tracker.recordAppOpen(now: day(offset)) }
        #expect(tracker.activeDayCount == 5)
        #expect(!tracker.isEligible)
        #expect(!tracker.isPromptPending)

        // Sixth distinct day meets the day threshold, but must not ask until an upload finishes.
        tracker.recordAppOpen(now: day(5))
        #expect(tracker.activeDayCount == 6)
        #expect(tracker.isEligible)
        #expect(!tracker.isPromptPending)

        tracker.recordSuccessfulUpload()
        #expect(tracker.isPromptPending)
    }

    @Test func doesNotAskAgainOnSameVersion() {
        let (tracker, _) = tracker(version: "1.0")
        for offset in 0..<6 { tracker.recordAppOpen(now: day(offset)) }
        for _ in 0..<6 { tracker.recordSuccessfulUpload() }
        #expect(tracker.isPromptPending)

        tracker.markAskedThisVersion()
        #expect(!tracker.isPromptPending)
        #expect(!tracker.isEligible)

        tracker.recordSuccessfulUpload()
        #expect(!tracker.isPromptPending)
        #expect(!tracker.isEligible)
    }

    @Test func feedbackBlocksForeverAcrossVersions() {
        let defaults = UserDefaults(suiteName: "review-prompt-feedback-\(UUID().uuidString)")!
        let (tracker, _) = tracker(defaults: defaults, version: "1.0")
        for offset in 0..<6 { tracker.recordAppOpen(now: day(offset)) }
        for _ in 0..<6 { tracker.recordSuccessfulUpload() }
        tracker.markFeedbackProvided()
        #expect(!tracker.isEligible)
        #expect(!tracker.isPromptPending)

        let later = ReviewPromptTracker(
            defaults: defaults,
            calendar: {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = TimeZone(identifier: "UTC")!
                return calendar
            }(),
            versionProvider: { "1.1" }
        )
        later.recordSuccessfulUpload()
        #expect(!later.isEligible)
        #expect(!later.isPromptPending)
        #expect(later.hasProvidedFeedback)
    }

    @Test func newVersionCanAskAgainAfterPriorAsk() {
        let defaults = UserDefaults(suiteName: "review-prompt-version-\(UUID().uuidString)")!
        var version = "1.0"
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let tracker = ReviewPromptTracker(defaults: defaults, calendar: calendar, versionProvider: { version })
        for offset in 0..<6 { tracker.recordAppOpen(now: day(offset)) }
        for _ in 0..<6 { tracker.recordSuccessfulUpload() }
        tracker.markAskedThisVersion()

        version = "1.1"
        #expect(tracker.isEligible)
        tracker.recordSuccessfulUpload()
        #expect(tracker.isPromptPending)
    }

    @Test func rateRowShowsFromTheThirdDifferentDay() {
        let (tracker, defaults) = tracker()
        #expect(!tracker.showsRateRow)
        // Several opens on one day count once.
        for _ in 0..<5 { tracker.recordAppOpen(now: day(0)) }
        #expect(!tracker.showsRateRow)
        // The days don't have to be in a row.
        tracker.recordAppOpen(now: day(4))
        #expect(!tracker.showsRateRow)
        tracker.recordAppOpen(now: day(9))
        #expect(tracker.showsRateRow)
        // It doesn't bring the automatic prompt forward.
        #expect(!tracker.isEligible)
        #expect(!tracker.isPromptPending)

        // Saved days still count after a relaunch.
        let (relaunched, _) = self.tracker(defaults: defaults)
        #expect(relaunched.showsRateRow)
    }

    @Test func rateRowStaysAfterFeedbackOrAnAutomaticPrompt() {
        let (tracker, _) = tracker()
        for offset in 0..<3 { tracker.recordAppOpen(now: day(offset)) }
        tracker.markAskedThisVersion()
        tracker.markFeedbackProvided()
        #expect(tracker.showsRateRow)
    }

    @Test func rateLinkOpensTheStoreReviewPage() {
        #expect(AppConfig.writeReviewURL.absoluteString
                == "https://apps.apple.com/app/id6838749858?action=write-review")
    }
}

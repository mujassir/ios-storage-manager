import Foundation
import Observation

/// Decides when to ask for an App Store review.
///
/// Rules:
/// - Must have opened the app on more than 5 different calendar days
/// - Must have completed more than 5 cloud uploads
/// - Ask only after a successful upload completes (so if uploads already
///   crossed the threshold and active days catch up later, the ask waits
///   for the next upload)
/// - Once asked, don't ask again on the same marketing version
/// - If the user sends feedback from Settings, never ask again
@Observable
final class ReviewPromptTracker {
    static let requiredActiveDays = 5
    static let requiredUploads = 5
    /// Days of use before Settings shows its Rate Offload row. Separate from the automatic prompt's rules.
    static let rateRowActiveDays = 3

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let versionProvider: () -> String

    private(set) var activeDayCount: Int
    private(set) var successfulUploadCount: Int
    private(set) var lastAskedVersion: String
    private(set) var hasProvidedFeedback: Bool
    /// True after an eligible upload finishes, until the system review prompt is requested.
    private(set) var isPromptPending: Bool

    private enum Keys {
        static let activeDays = "review.activeDays"
        static let uploads = "review.successfulUploads"
        static let askedVersion = "review.lastAskedVersion"
        static let feedback = "review.hasProvidedFeedback"
        static let pending = "review.promptPending"
    }

    init(
        defaults: UserDefaults = .standard,
        calendar: Calendar = .current,
        versionProvider: @escaping () -> String = {
            Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        }
    ) {
        self.defaults = defaults
        self.calendar = calendar
        self.versionProvider = versionProvider
        activeDayCount = (defaults.array(forKey: Keys.activeDays) as? [String])?.count ?? 0
        successfulUploadCount = defaults.integer(forKey: Keys.uploads)
        lastAskedVersion = defaults.string(forKey: Keys.askedVersion) ?? ""
        hasProvidedFeedback = defaults.bool(forKey: Keys.feedback)
        isPromptPending = defaults.bool(forKey: Keys.pending)
    }

    var currentVersion: String { versionProvider() }

    /// Both thresholds met, feedback never given, and not yet asked on this version.
    var isEligible: Bool {
        !hasProvidedFeedback
            && lastAskedVersion != currentVersion
            && activeDayCount > Self.requiredActiveDays
            && successfulUploadCount > Self.requiredUploads
    }

    /// Settings shows Rate Offload once the app has been opened on 3 different days.
    var showsRateRow: Bool { activeDayCount >= Self.rateRowActiveDays }

    /// Records today's open. Safe to call on every foreground.
    func recordAppOpen(now: Date = .now) {
        let day = dayKey(for: now)
        var days = Set(defaults.array(forKey: Keys.activeDays) as? [String] ?? [])
        guard days.insert(day).inserted else { return }
        defaults.set(Array(days).sorted(), forKey: Keys.activeDays)
        activeDayCount = days.count
        // Days catching up after uploads already crossed the threshold must not
        // prompt on open — only the next completed upload may.
    }

    /// Call after one video finishes uploading to a cloud (verified or kept-on-phone).
    func recordSuccessfulUpload() {
        successfulUploadCount += 1
        defaults.set(successfulUploadCount, forKey: Keys.uploads)
        guard isEligible else { return }
        setPromptPending(true)
    }

    func markAskedThisVersion() {
        lastAskedVersion = currentVersion
        defaults.set(lastAskedVersion, forKey: Keys.askedVersion)
        setPromptPending(false)
    }

    /// User chose to send feedback — never prompt for a review again.
    func markFeedbackProvided() {
        hasProvidedFeedback = true
        defaults.set(true, forKey: Keys.feedback)
        setPromptPending(false)
    }

    func dismissPendingPrompt() {
        setPromptPending(false)
    }

    private func setPromptPending(_ value: Bool) {
        isPromptPending = value
        defaults.set(value, forKey: Keys.pending)
    }

    private func dayKey(for date: Date) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 0
        let month = components.month ?? 0
        let day = components.day ?? 0
        return String(format: "%04d-%02d-%02d", year, month, day)
    }
}

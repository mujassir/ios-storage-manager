import Foundation

/// Values injected at build time from `Config/App.xcconfig` + `Secrets.xcconfig` via Info.plist.
nonisolated enum AppConfig {
    /// The main app's bundle ID, also inside extensions (whose own bundle IDs have a suffix).
    static var bundleID: String {
        let configured = string("SMAppBundleID")
        return configured.isEmpty ? (Bundle.main.bundleIdentifier ?? "com.yourco.offload") : configured
    }
    /// Shared container for the app, the Files extension and the widgets.
    static var appGroupID: String {
        let value = string("SMAppGroupID")
        return value.isEmpty ? "group.\(bundleID)" : value
    }
    /// Keychain group shared with the Files extension so it can download videos on demand.
    static var keychainAccessGroup: String { string("SMKeychainAccessGroup") }
    static let urlScheme = "offload"
    static var googleClientID: String { string("SMGoogleClientID") }
    static var microsoftClientID: String { string("SMMicrosoftClientID") }
    static var dropboxAppKey: String { string("SMDropboxAppKey") }
    static var pcloudClientID: String { string("SMPCloudClientID") }
    static var cloudKitContainer: String {
        let value = string("SMCloudKitContainer")
        return value.isEmpty ? "iCloud.\(bundleID)" : value
    }
    /// False for builds signed without the iCloud capability (e.g. a free personal team), where touching
    /// CloudKit traps instead of throwing. Set `CLOUDKIT_ENABLED = NO` in Secrets.xcconfig for those.
    static var cloudKitEnabled: Bool { string("SMCloudKitEnabled").uppercased() != "NO" }
    static var moveTaskIdentifier: String { "\(bundleID).move" }
    static var shrinkTaskIdentifier: String { "\(bundleID).shrink" }
    static var autoMoveTaskIdentifier: String { "\(bundleID).automove" }
    static var autoShrinkTaskIdentifier: String { "\(bundleID).autoshrink" }
    static var duplicatesTaskIdentifier: String { "\(bundleID).duplicates" }
    static var photosTaskIdentifier: String { "\(bundleID).photos" }
    static var storageCheckTaskIdentifier: String { "\(bundleID).storagecheck" }
    static let fileProviderDomainID = "library"
    static let websiteURL = URL(string: "https://mujassir.com/offload/")!
    static let privacyPolicyURL = URL(string: "https://mujassir.com/offload/privacy/")!
    static let termsURL = URL(string: "https://mujassir.com/offload/terms/")!
    /// Offload's App Store page with the review form open (Apple ID 6838749858, com.mujassir.offload).
    static let writeReviewURL = URL(string: "https://apps.apple.com/app/id6838749858?action=write-review")!
    /// Opens Mail with a pre-filled subject for product feedback.
    static let feedbackURL = URL(string: "mailto:hello@mujassir.com?subject=Offload%20Feedback")!

    /// Name of the app's root folder inside each cloud account.
    static let cloudRootFolderName = "Offload"
    static let manifestFilename = "index.json"

    private static func string(_ key: String) -> String {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}

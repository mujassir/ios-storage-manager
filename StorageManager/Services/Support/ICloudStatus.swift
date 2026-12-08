import Foundation
import CloudKit

/// Whether the user's catalog can sync through iCloud.
enum ICloudStatus: Equatable {
    case checking
    case available
    case noAccount
    case restricted
    case temporarilyUnavailable
    /// This build isn't signed for iCloud.
    case unsupported

    var message: String? {
        switch self {
        case .unsupported: String(localized: "iCloud sync is off in this build, so your cloud library is saved on this iPhone and in each cloud account only.")
        case .checking, .available: nil
        case .noAccount: String(localized: "Sign in to iCloud in Settings so your cloud library is backed up and appears on your other devices. Until then it's saved on this iPhone and in each cloud account.")
        case .restricted: String(localized: "iCloud is restricted on this iPhone, so your cloud library is saved on this iPhone and in each cloud account only.")
        case .temporarilyUnavailable: String(localized: "iCloud is temporarily unavailable. Your library will sync when it's back.")
        }
    }

    static func check() async -> ICloudStatus {
        #if DEBUG
        // App Store screenshots from the simulator: hide the "iCloud sync is off in this build" banner.
        if ProcessInfo.processInfo.arguments.contains("-screenshots") { return .available }
        #endif
        guard AppConfig.cloudKitEnabled else { return .unsupported }
        guard let status = try? await CKContainer(identifier: AppConfig.cloudKitContainer).accountStatus() else {
            return .temporarilyUnavailable
        }
        switch status {
        case .available: return .available
        case .noAccount: return .noAccount
        case .restricted: return .restricted
        default: return .temporarilyUnavailable
        }
    }
}

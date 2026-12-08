import Foundation
import LocalAuthentication
import Observation

/// Optional Face ID / Touch ID lock for the app's UI. Uploads keep running while locked;
/// only what's on screen is hidden.
@Observable
final class AppLock {
    enum Method {
        case faceID, touchID, opticID, passcode, none

        var title: String {
            switch self {
            case .faceID: "Face ID"
            case .touchID: "Touch ID"
            case .opticID: "Optic ID"
            case .passcode, .none: String(localized: "Passcode")
            }
        }

        var systemImage: String {
            switch self {
            case .faceID: "faceid"
            case .touchID: "touchid"
            case .opticID: "opticid"
            case .passcode, .none: "lock"
            }
        }
    }

    @ObservationIgnored private let settings: AppSettings
    /// True from launch (when enabled) and after the app goes to the background, until the user unlocks.
    private(set) var isLocked: Bool
    private(set) var isAuthenticating = false
    /// Prompt once per lock on its own; after a cancel the user taps Unlock, so the prompt doesn't loop
    /// (the Face ID sheet itself makes the app inactive and active again).
    @ObservationIgnored private var promptPending: Bool

    init(settings: AppSettings) {
        self.settings = settings
        isLocked = settings.requireBiometricUnlock
        promptPending = settings.requireBiometricUnlock
    }

    /// What the device will use to unlock; `.none` when no passcode is set (the lock can't be turned on).
    var method: Method {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return .none }
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        default: return .passcode
        }
    }

    var isAvailable: Bool { method != .none }

    /// Called when the app moves to the background.
    func lockIfEnabled() {
        guard settings.requireBiometricUnlock else { return }
        isLocked = true
        promptPending = true
    }

    /// Called when the app becomes active: shows the Face ID prompt once after a lock.
    func unlockOnActivate() async {
        guard promptPending else { return }
        promptPending = false
        await unlock()
    }

    func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        if await authenticate(reason: String(localized: "Unlock Offload")) { isLocked = false }
    }

    /// Turning the lock on or off asks for Face ID first, so someone else can't change it.
    func setEnabled(_ enabled: Bool) async {
        guard enabled != settings.requireBiometricUnlock else { return }
        let reason = enabled ? String(localized: "Turn on \(method.title) for Offload") : String(localized: "Turn off \(method.title) for Offload")
        guard await authenticate(reason: reason) else { return }
        settings.requireBiometricUnlock = enabled
    }

    /// Falls back to the device passcode if Face ID fails or isn't enrolled.
    private func authenticate(reason: String) async -> Bool {
        isAuthenticating = true
        defer { isAuthenticating = false }
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}

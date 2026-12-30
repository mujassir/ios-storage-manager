import Foundation
import SwiftUI
import Observation

/// Light, dark, or follow the iPhone's setting.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: String(localized: "System")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }

    /// nil follows the iPhone's appearance.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Where the tabs sit on iPad. iPhone always has them at the bottom.
enum TabBarPosition: String, CaseIterable, Identifiable {
    case top, bottom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .top: String(localized: "Top")
        case .bottom: String(localized: "Bottom")
        }
    }
}

/// User preferences, persisted in the App Group defaults so extensions see them too (per device; not synced).
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults

    var hasCompletedOnboarding: Bool { didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.onboarding) } }
    var wifiOnly: Bool { didSet { defaults.set(wifiOnly, forKey: NetworkPolicy.wifiOnlyKey) } }
    var pauseOnLowPower: Bool { didSet { defaults.set(pauseOnLowPower, forKey: TransferThrottle.pauseOnLowPowerKey) } }
    var deleteAfterMove: Bool { didSet { defaults.set(deleteAfterMove, forKey: Keys.deleteAfterMove) } }
    var useAppleIntelligence: Bool { didSet { defaults.set(useAppleIntelligence, forKey: Keys.useAI) } }
    var appearance: AppAppearance { didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) } }
    /// iPad only: tabs at the top (with a sidebar in landscape) or at the bottom like iPhone.
    var tabBarPosition: TabBarPosition { didSet { defaults.set(tabBarPosition.rawValue, forKey: Keys.tabBarPosition) } }
    /// The `WhatsNew.edition` last shown (or skipped by a new install).
    var lastSeenWhatsNewEdition: Int { didSet { defaults.set(lastSeenWhatsNewEdition, forKey: Keys.whatsNew) } }
    var requireBiometricUnlock: Bool { didSet { defaults.set(requireBiometricUnlock, forKey: Keys.biometricLock) } }
    /// How long the Shrink quality preview is: 5 or 10 seconds.
    var previewClipSeconds: Int { didSet { defaults.set(previewClipSeconds, forKey: Keys.previewClip) } }
    static let previewClipChoices = [5, 10]

    private enum Keys {
        static let onboarding = "settings.onboardingDone"
        static let deleteAfterMove = "settings.deleteAfterMove"
        static let useAI = "settings.useAppleIntelligence"
        static let appearance = "settings.appearance"
        static let tabBarPosition = "settings.tabBarPosition"
        static let biometricLock = "settings.requireBiometricUnlock"
        static let whatsNew = "settings.lastSeenWhatsNewEdition"
        static let previewClip = "settings.previewClipSeconds"
    }

    init(defaults: UserDefaults = SharedContainer.defaults) {
        self.defaults = defaults
        defaults.register(defaults: [
            NetworkPolicy.wifiOnlyKey: true,
            TransferThrottle.pauseOnLowPowerKey: true,
            Keys.deleteAfterMove: false,
            Keys.useAI: true,
            Keys.previewClip: 5,
        ])
        hasCompletedOnboarding = defaults.bool(forKey: Keys.onboarding)
        wifiOnly = defaults.bool(forKey: NetworkPolicy.wifiOnlyKey)
        pauseOnLowPower = defaults.bool(forKey: TransferThrottle.pauseOnLowPowerKey)
        deleteAfterMove = defaults.bool(forKey: Keys.deleteAfterMove)
        useAppleIntelligence = defaults.bool(forKey: Keys.useAI)
        appearance = AppAppearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        tabBarPosition = TabBarPosition(rawValue: defaults.string(forKey: Keys.tabBarPosition) ?? "") ?? .top
        requireBiometricUnlock = defaults.bool(forKey: Keys.biometricLock)
        lastSeenWhatsNewEdition = defaults.integer(forKey: Keys.whatsNew)
        let clip = defaults.integer(forKey: Keys.previewClip)
        previewClipSeconds = Self.previewClipChoices.contains(clip) ? clip : 5
    }
}

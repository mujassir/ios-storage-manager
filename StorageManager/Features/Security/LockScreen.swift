import SwiftUI
import UIKit

/// Shows the lock screen in its own window above the app, so it also covers sheets,
/// full-screen players and the app-switcher snapshot (an overlay on the root view can't).
@MainActor
final class LockWindowPresenter {
    private var windows: [ObjectIdentifier: UIWindow] = [:]

    func update(isLocked: Bool, appLock: AppLock, appearance: AppAppearance) {
        guard isLocked else {
            windows.values.forEach { $0.isHidden = true }
            windows.removeAll()
            return
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes where windows[ObjectIdentifier(scene)] == nil {
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert + 1
            let host = UIHostingController(rootView: LockScreenView().environment(appLock))
            window.rootViewController = host
            window.overrideUserInterfaceStyle = appearance.uiStyle
            window.isHidden = false
            windows[ObjectIdentifier(scene)] = window
        }
    }
}

private extension AppAppearance {
    var uiStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Shown over everything while the app is locked.
struct LockScreenView: View {
    @Environment(AppLock.self) private var appLock

    var body: some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.tint)
                Text("Offload is Locked")
                    .font(.title2.bold())
                Button {
                    Task { await appLock.unlock() }
                } label: {
                    Label("Unlock with \(appLock.method.title)", systemImage: appLock.method.systemImage)
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(appLock.isAuthenticating)
            }
            .padding()
        }
    }
}

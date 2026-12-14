import StoreKit
import SwiftUI
import UIKit

/// Settings → More from Mujassir: the developer's other apps. Tapping one opens
/// its App Store page inside Offload, so it can be downloaded without leaving.
struct MoreAppsView: View {
    struct App: Identifiable {
        /// The App Store Apple ID.
        let id: Int
        let name: String
        let subtitle: LocalizedStringResource
        /// An image in Assets.xcassets.
        let icon: String
    }

    static let apps: [App] = [
        App(id: 6838230184, name: "Cassette", subtitle: "Offline music player", icon: "MoreAppsCassette"),
        App(id: 6838771772, name: "RunCheck", subtitle: "Walk & run stats", icon: "MoreAppsRunCheck"),
    ]

    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 48

    var body: some View {
        List(Self.apps) { app in
            Button {
                AppStorePage.show(appID: app.id)
            } label: {
                HStack(spacing: 12) {
                    Image(app.icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: iconSize, height: iconSize)
                        .clipShape(RoundedRectangle(cornerRadius: iconSize * 0.23, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: iconSize * 0.23, style: .continuous)
                                .strokeBorder(.quaternary, lineWidth: 0.5)
                        }
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: app.name)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(app.subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityHint(Text("Opens in the App Store"))
        }
        .readableContentWidth()
        .navigationTitle("More from Mujassir")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Shows an app's App Store page over the current screen, or opens the
/// App Store if the page can't load.
@MainActor
enum AppStorePage {
    private static let delegate = Delegate()

    static func show(appID: Int) {
        let storeURL = URL(string: "https://apps.apple.com/app/id\(appID)")!
        guard let presenter = topViewController() else {
            UIApplication.shared.open(storeURL)
            return
        }
        let store = SKStoreProductViewController()
        store.delegate = delegate
        presenter.present(store, animated: true)
        store.loadProduct(withParameters: [SKStoreProductParameterITunesItemIdentifier: NSNumber(value: appID)]) { loaded, _ in
            guard !loaded else { return }
            Task { @MainActor in
                // Only fall back if the page is still up: if the person already closed it,
                // don't send them to the App Store anyway.
                guard store.presentingViewController != nil, !store.isBeingDismissed else { return }
                store.dismiss(animated: true) { UIApplication.shared.open(storeURL) }
            }
        }
    }

    private static func topViewController() -> UIViewController? {
        // The app's own window in the active scene: not the app-lock window, which sits
        // above it at a higher level while locked.
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap(\.windows)
            .filter { $0.windowLevel == .normal && !$0.isHidden }
        let window = windows.first { $0.isKeyWindow } ?? windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    private final class Delegate: NSObject, SKStoreProductViewControllerDelegate {
        func productViewControllerDidFinish(_ viewController: SKStoreProductViewController) {
            viewController.dismiss(animated: true)
        }
    }
}

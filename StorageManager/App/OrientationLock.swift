import UIKit
import UserNotifications

/// Answers iOS's question of which orientations Offload supports, from `OrientationLock`.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// The `offload://` link a notification opens when tapped, in its `userInfo`.
    nonisolated static let linkKey = "link"

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        // Not the async version: iOS expects the completion on the main thread, where it calls this.
        if let link = response.notification.request.content.userInfo[Self.linkKey] as? String, let url = URL(string: link) {
            MainActor.assumeIsolated { UIApplication.shared.open(url) }
        }
        completionHandler()
    }

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}

/// Offload is portrait on iPhone (any orientation on iPad); the video player can turn to landscape on request.
enum OrientationLock {
    static var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    static private(set) var mask: UIInterfaceOrientationMask = isPhone ? .portrait : .all

    /// Turns the screen to landscape or back to portrait (iPhone only).
    static func rotate(toLandscape landscape: Bool) {
        guard isPhone else { return }
        mask = landscape ? .landscape : .portrait
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first else { return }
        // Every controller on screen (the player is presented over the tabs) reads the new mask.
        var controller = scene.keyWindow?.rootViewController
        while let current = controller {
            current.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller = current.presentedViewController
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    }
}

import Foundation
import Network
import Observation

/// Watches the device's connection so uploads can say why they're waiting instead of sitting at 0%.
@Observable
final class NetworkMonitor {
    enum Connection: Equatable {
        case wifi
        case wired
        case cellular
        /// No usable connection. `cellularDenied`: mobile data is turned off for Offload in iOS Settings.
        case offline(cellularDenied: Bool)
    }

    private(set) var connection: Connection = .wifi

    @ObservationIgnored private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let connection = Self.connection(for: path)
            Task { @MainActor in self?.connection = connection }
        }
        monitor.start(queue: DispatchQueue(label: "Offload.network-monitor"))
    }

    deinit { monitor.cancel() }

    nonisolated private static func connection(for path: NWPath) -> Connection {
        guard path.status == .satisfied else {
            return .offline(cellularDenied: path.unsatisfiedReason == .cellularDenied)
        }
        if path.usesInterfaceType(.wifi) { return .wifi }
        if path.usesInterfaceType(.wiredEthernet) { return .wired }
        if path.usesInterfaceType(.cellular) { return .cellular }
        return .wifi
    }
}

/// Why an upload is waiting for the network, in words for the progress screen.
enum NetworkWaitReason: Equatable {
    case wifiOnly
    case offline
    case cellularDenied
    case wifiNotReachingInternet
    case cellularNotReachingInternet
    case slowConnection

    var message: String {
        switch self {
        case .wifiOnly: String(localized: "Waiting for Wi-Fi. “Upload on Wi-Fi only” is on.")
        case .offline: String(localized: "No internet connection. Waiting for Wi-Fi or mobile data.")
        case .cellularDenied: String(localized: "Mobile data is off for Offload in iOS Settings. Waiting for Wi-Fi.")
        case .wifiNotReachingInternet: String(localized: "Wi-Fi is connected but not reaching the internet. Retrying…")
        case .cellularNotReachingInternet: String(localized: "Mobile data isn't reaching the internet. Retrying…")
        case .slowConnection: String(localized: "Connection is slow. Still uploading…")
        }
    }

    var systemImage: String {
        switch self {
        case .wifiOnly: "wifi"
        case .offline, .cellularDenied: "wifi.slash"
        case .wifiNotReachingInternet: "wifi.exclamationmark"
        case .cellularNotReachingInternet: "antenna.radiowaves.left.and.right.slash"
        case .slowConnection: "tortoise"
        }
    }

    /// The upload can't start until the connection changes (as opposed to retrying on the same one).
    var isBlocking: Bool {
        switch self {
        case .wifiOnly, .offline, .cellularDenied: true
        default: false
        }
    }
}

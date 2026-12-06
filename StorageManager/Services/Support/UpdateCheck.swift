import Foundation

/// Asks the App Store for Offload's latest version (Apple's public lookup, by bundle ID; nothing about the
/// user is sent) and compares it with the one running.
nonisolated enum UpdateCheck {
    enum Outcome: Equatable {
        /// The running version is the newest (or newer, as on TestFlight).
        case upToDate(current: String)
        case available(version: String, current: String, storeURL: URL)
        /// Not on the App Store in this region.
        case notListed
    }

    struct LookupResponse: Decodable {
        struct App: Decodable {
            let version: String
            let trackViewUrl: URL
        }
        let results: [App]
    }

    static func check(bundleID: String, current: String, region: String?) async throws -> Outcome {
        var components = URLComponents(string: "https://itunes.apple.com/lookup")!
        components.queryItems = [URLQueryItem(name: "bundleId", value: bundleID)]
            + (region.map { [URLQueryItem(name: "country", value: $0.lowercased())] } ?? [])
        var request = URLRequest(url: components.url!)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return outcome(for: try JSONDecoder().decode(LookupResponse.self, from: data), current: current)
    }

    static func outcome(for response: LookupResponse, current: String) -> Outcome {
        guard let app = response.results.first else { return .notListed }
        return isNewer(app.version, than: current)
            ? .available(version: app.version, current: current, storeURL: app.trackViewUrl)
            : .upToDate(current: current)
    }

    /// Compares dotted versions number by number: "1.10" is newer than "1.9", "1.2" equals "1.2.0".
    static func isNewer(_ version: String, than other: String) -> Bool {
        let a = version.split(separator: ".").map { Int($0) ?? 0 }
        let b = other.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }
}

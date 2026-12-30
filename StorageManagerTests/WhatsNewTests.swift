import Testing
import Foundation
@testable import StorageManager

struct WhatsNewTests {
    /// Someone who skipped a version hears about it too; someone up to date sees nothing.
    @Test func showsEverythingSinceTheLastSeenEdition() {
        let latest = WhatsNew.features(since: WhatsNew.edition - 1)
        #expect(!latest.isEmpty)
        #expect(latest.allSatisfy { $0.edition == WhatsNew.edition })
        // Everything since the first edition (the one before may be iPad-only, so empty on iPhone).
        let skipped = WhatsNew.features(since: 0)
        #expect(skipped.count > latest.count)
        #expect(Array(skipped.prefix(latest.count)).map(\.id) == latest.map(\.id))
        #expect(WhatsNew.features(since: WhatsNew.edition).isEmpty)
    }
}

struct UpdateCheckTests {
    @Test func comparesVersionsNumberByNumber() {
        #expect(UpdateCheck.isNewer("1.3.0", than: "1.2.0"))
        #expect(UpdateCheck.isNewer("1.10", than: "1.9"))
        #expect(!UpdateCheck.isNewer("1.2", than: "1.2.0"))
        #expect(!UpdateCheck.isNewer("1.2.0", than: "1.3.0"))
    }

    /// A TestFlight build newer than the store counts as up to date; no result means not listed here.
    @Test func outcomeFromTheStoreLookup() throws {
        let url = try #require(URL(string: "https://apps.apple.com/app/id1"))
        let store = UpdateCheck.LookupResponse(results: [.init(version: "1.2.0", trackViewUrl: url)])
        #expect(UpdateCheck.outcome(for: store, current: "1.1.0") == .available(version: "1.2.0", current: "1.1.0", storeURL: url))
        #expect(UpdateCheck.outcome(for: store, current: "1.3.0") == .upToDate(current: "1.3.0"))
        #expect(UpdateCheck.outcome(for: .init(results: []), current: "1.3.0") == .notListed)
    }
}

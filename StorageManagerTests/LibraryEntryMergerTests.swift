import Foundation
import SwiftData
import Testing
@testable import StorageManager

@MainActor
struct LibraryEntryMergerTests {
    /// One device's library: its own in-memory store and settings.
    private struct Device {
        let container: ModelContainer
        let merger: LibraryEntryMerger
        var context: ModelContext { container.mainContext }

        init() throws {
            let schema = Schema([LinkedAccount.self, MovedVideo.self])
            container = try ModelContainer(for: schema, configurations: ModelConfiguration(
                UUID().uuidString, schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
            merger = LibraryEntryMerger(defaults: UserDefaults(suiteName: "merge-tests-\(UUID().uuidString)")!)
        }

        func entries() throws -> [MovedVideo] { try context.fetch(FetchDescriptor<MovedVideo>()) }
        func ids() throws -> Set<String> { Set(try entries().map(\.entryID)) }

        @discardableResult
        func add(_ id: String, file: String = "file", user: String = "user", provider: ProviderKind = .googleDrive,
                 catalogID: UUID = LibraryEntryMergerTests.catalogID, _ change: (MovedVideo) -> Void = { _ in }) throws -> MovedVideo {
            let entry = MovedVideo(
                originalFilename: "IMG_1.MOV", title: "", placeName: "", keywords: "", sizeBytes: 100, durationSeconds: 5,
                pixelWidth: 1920, pixelHeight: 1080, createdAt: Date(timeIntervalSince1970: 1_000), location: nil,
                originalAssetIdentifier: "", provider: provider, providerUserID: user, remoteFileID: file,
                remotePath: "Videos/IMG_1.MOV", checksum: "abc", thumbnailJPEG: nil)
            entry.catalogID = catalogID
            entry.entryID = id
            entry.movedAt = Date(timeIntervalSince1970: 2_000)
            entry.deletedFromDevice = true
            entry.isVerified = true
            change(entry)
            context.insert(entry)
            try context.save()
            return entry
        }

        /// iCloud delivering another device's deletions.
        func receiveDeletions(_ deleted: Set<String>) throws {
            for entry in try entries() where deleted.contains(entry.entryID) { context.delete(entry) }
            try context.save()
        }
    }

    private static let catalogID = UUID()

    // MARK: What merges

    @Test func newEntriesHaveTheirOwnID() throws {
        let key = AccountKey(provider: .dropbox, providerUserID: "u")
        let line = CatalogManifest.Entry(
            catalogID: UUID(), originalFilename: "a.mov", title: "", placeName: "", keywords: "", sizeBytes: 1, durationSeconds: 1,
            pixelWidth: 1, pixelHeight: 1, createdAt: nil, latitude: nil, longitude: nil, remoteFileID: "f", remotePath: "p",
            checksum: "c", movedAt: .now)
        let a = MovedVideo(manifestEntry: line, account: key), b = MovedVideo(manifestEntry: line, account: key)
        #expect(!a.entryID.isEmpty)
        #expect(a.entryID != b.entryID)
        #expect(!a.entryID.hasPrefix(LibraryEntryMerger.backfillPrefix))
    }

    @Test func identicalEntriesBecomeOne() throws {
        let device = try Device()
        try device.add("b"); try device.add("a"); try device.add("c")
        #expect(device.merger.run(context: device.context) == 2)
        #expect(try device.ids() == ["a"])
        #expect(device.merger.run(context: device.context) == 0)
        #expect(try device.ids() == ["a"])
    }

    @Test func sameFileUnderAnotherCatalogIDMerges() throws {
        let device = try Device()
        try device.add("a", catalogID: UUID()); try device.add("b", catalogID: UUID())
        #expect(device.merger.run(context: device.context) == 1)
        #expect(try device.ids() == ["a"])
    }

    @Test func differentItemsStay() throws {
        let device = try Device()
        try device.add("a"); try device.add("b", file: "other"); try device.add("c", user: "someone else")
        try device.add("d", provider: .dropbox)
        // Without a file ID nothing says they're the same.
        try device.add("e", file: ""); try device.add("f", file: "")
        #expect(device.merger.run(context: device.context) == 0)
        #expect(try device.entries().count == 6)
    }

    @Test func keepsTheMostCompleteData() throws {
        let device = try Device()
        try device.add("a") { $0.isVerified = false; $0.checksum = "local-checksum" }
        try device.add("b") {
            $0.title = "Beach"; $0.placeName = "Santa Monica"; $0.latitude = 34; $0.longitude = -118
            $0.thumbnailJPEG = Data([1, 2, 3]); $0.shareURLString = "https://example.com/x"; $0.sharePermissionID = "p"
        }
        try device.add("c") {
            $0.originalAssetIdentifier = "asset"; $0.deletedFromDevice = false; $0.isPhoto = true; $0.isArchiveCopy = true
            $0.movedAt = Date(timeIntervalSince1970: 1_500)
        }
        device.merger.run(context: device.context)
        let kept = try #require(try device.entries().first)
        #expect(try device.entries().count == 1)
        #expect(kept.entryID == "a" && kept.catalogID == Self.catalogID)
        #expect(kept.title == "Beach" && kept.placeName == "Santa Monica")
        #expect(kept.latitude == 34 && kept.longitude == -118)
        #expect(kept.thumbnailJPEG == Data([1, 2, 3]))
        #expect(kept.shareURLString == "https://example.com/x" && kept.sharePermissionID == "p")
        #expect(kept.isVerified && kept.checksum == "abc")
        #expect(kept.isPhoto && kept.isArchiveCopy)
        #expect(kept.movedAt == Date(timeIntervalSince1970: 1_500))
        // From the entry that knows the original, not the rebuilt ones that only assume it's gone.
        #expect(kept.originalAssetIdentifier == "asset" && !kept.deletedFromDevice)
    }

    @Test func entriesWithDifferentOriginalsOrLinksStayButShowOnce() throws {
        for path in [\MovedVideo.originalAssetIdentifier, \.shrunkCopyIdentifier, \.shareURLString] {
            let device = try Device()
            try device.add("a") { $0[keyPath: path] = "one" }
            try device.add("b") { $0[keyPath: path] = "two" }
            #expect(device.merger.run(context: device.context) == 0)
            #expect(try device.entries().count == 2)
            #expect(LibraryEntryMerger.unique(try device.entries()).map(\.entryID) == ["a"])
            #expect(LibraryEntryMerger.unique(try device.entries()) { $0[keyPath: path] == "two" }.map(\.entryID) == ["b"])
        }
    }

    @Test func anEntryOnScreenIsLeftAlone() throws {
        let device = try Device()
        let shown = try device.add("b"); try device.add("a")
        let token = UUID()
        device.merger.hold(shown.cloudFileKey, token: token)
        #expect(device.merger.run(context: device.context) == 0)
        device.merger.release(token: token)
        #expect(device.merger.run(context: device.context) == 1)
    }

    // MARK: Two devices

    /// Both devices have every entry, stored in a different order, and merge before hearing from each other.
    @Test func devicesMergingAtOnceKeepTheSameEntry() throws {
        let ids = ["d", "a", "c", "b"]
        let phone = try Device(), pad = try Device()
        for (n, id) in ids.enumerated() { try phone.add(id) { $0.title = String(repeating: "x", count: n) } }
        for (n, id) in ids.enumerated().reversed() { try pad.add(id) { $0.title = String(repeating: "x", count: n) } }
        phone.merger.run(context: phone.context)
        pad.merger.run(context: pad.context)
        #expect(try phone.ids() == ["a"])
        #expect(try pad.ids() == ["a"])
        #expect(try phone.entries().first?.title == pad.entries().first?.title)
    }

    /// Every way entries can arrive: each device sees them in its own order and merges after each one. The
    /// deletions of both then reach both. One entry must be left, the same on each.
    @Test func anyArrivalOrderLeavesOneEntry() throws {
        let ids = ["a", "b", "c"]
        let orders = ids.flatMap { x in ids.filter { $0 != x }.flatMap { y in ids.filter { $0 != x && $0 != y }.map { [x, y, $0] } } }
        #expect(orders.count == 6)
        for first in orders {
            for second in orders {
                var deleted: Set<String> = []
                let devices = [try Device(), try Device()]
                for (device, order) in zip(devices, [first, second]) {
                    for id in order {
                        try device.add(id) { $0.title = "title \(id)"; $0.placeName = id == "c" ? "Paris" : "" }
                        let before = try device.ids()
                        device.merger.run(context: device.context)
                        deleted.formUnion(before.subtracting(try device.ids()))
                    }
                }
                for device in devices {
                    try device.receiveDeletions(deleted)
                    #expect(try device.ids() == ["a"], "\(first) \(second)")
                    #expect(try device.entries().first?.title == "title c")
                    #expect(try device.entries().first?.placeName == "Paris")
                }
            }
        }
    }

    // MARK: Entries from versions without an ID

    @Test func oldEntriesGetAnIDAndWaitBeforeMerging() throws {
        let device = try Device()
        try device.add(""); try device.add("")
        let start = Date(timeIntervalSince1970: 10_000)
        #expect(device.merger.run(context: device.context, now: start) == 0)
        let ids = try device.ids()
        #expect(ids.count == 2 && ids.allSatisfy { $0.hasPrefix(LibraryEntryMerger.backfillPrefix) })
        // Shown once meanwhile.
        #expect(LibraryEntryMerger.unique(try device.entries()).count == 1)
        #expect(device.merger.run(context: device.context, now: start + LibraryEntryMerger.settleTime - 1) == 0)
        #expect(try device.ids() == ids)
        #expect(device.merger.run(context: device.context, now: start + LibraryEntryMerger.settleTime) == 1)
        #expect(try device.ids() == [ids.min()!])
    }

    @Test func aChangedIDStartsTheWaitAgain() throws {
        let device = try Device()
        try device.add("m-b"); let other = try device.add("m-c")
        let start = Date(timeIntervalSince1970: 10_000)
        device.merger.run(context: device.context, now: start)
        // iCloud settled on the ID another device gave it.
        other.entryID = "m-a"
        #expect(device.merger.run(context: device.context, now: start + LibraryEntryMerger.settleTime) == 0)
        #expect(device.merger.run(context: device.context, now: start + 2 * LibraryEntryMerger.settleTime) == 1)
        #expect(try device.ids() == ["m-a"])
    }

    @Test func anEntryMadeWithAnIDWinsOverOldOnesAtOnce() throws {
        let device = try Device()
        try device.add("m-1"); try device.add("z"); try device.add("")
        #expect(device.merger.run(context: device.context) == 2)
        #expect(try device.ids() == ["z"])
    }

    // MARK: Deleting an item, and index.json

    @Test func deletingAnItemFindsAllItsEntriesAndNoOthers() throws {
        let device = try Device()
        let item = try device.add("a"); try device.add("b", catalogID: UUID())
        try device.add("c", file: "other"); try device.add("d", user: "someone else")
        let key = try #require(item.cloudFileKey)
        #expect(Set(LibraryEntryMerger.entries(for: key, in: device.context).map(\.entryID)) == ["a", "b"])
    }

    private func line(_ id: UUID, file: String) -> CatalogManifest.Entry {
        CatalogManifest.Entry(
            catalogID: id, originalFilename: "a.mov", title: "", placeName: "", keywords: "", sizeBytes: 1, durationSeconds: 1,
            pixelWidth: 1, pixelHeight: 1, createdAt: nil, latitude: nil, longitude: nil, remoteFileID: file, remotePath: "p",
            checksum: "c", movedAt: .now)
    }

    @Test func manifestListsAFileOnceInAnyOrder() {
        let a = line(UUID(), file: "f"), b = line(UUID(), file: "f"), c = line(UUID(), file: "g")
        let d = line(UUID(), file: ""), e = line(UUID(), file: "")
        let empty = CatalogManifest(updatedAt: .now, entries: [])
        let one = empty.merging([a, c, d]).merging([b, e]), two = empty.merging([e, b]).merging([d, c, a])
        #expect(one.entries.count == 4)
        #expect(Set(one.entries.map(\.catalogID)) == Set(two.entries.map(\.catalogID)))
    }

    @Test func removingAFileRemovesItUnderAnyCatalogID() {
        let a = line(UUID(), file: "f"), c = line(UUID(), file: "g")
        let manifest = CatalogManifest(updatedAt: .now, entries: [a, c])
        #expect(manifest.removing(catalogIDs: [UUID()], files: ["f"]).entries.map(\.catalogID) == [c.catalogID])
        #expect(manifest.removing(catalogIDs: [UUID()]).entries.count == 2)
    }
}

import CoreData
import Foundation
import Observation
import SwiftData

/// The cloud file a library entry points to. Entries with the same key are the same item.
nonisolated struct CloudFileKey: Hashable, Sendable {
    let account: AccountKey
    let remoteFileID: String
}

extension MovedVideo {
    /// Nil when the entry has no file ID, so it can't be matched with another.
    var cloudFileKey: CloudFileKey? {
        remoteFileID.isEmpty ? nil : CloudFileKey(account: accountKey, remoteFileID: remoteFileID)
    }
}

/// Merges library entries that point to the same cloud file. iCloud can deliver the same item from two devices
/// that each rebuilt their library from `index.json`, or that each uploaded the same video (Dropbox answers an
/// identical upload with the file it already has).
///
/// Only the extra database entry is removed: never a cloud file or anything in Photos.
///
/// Devices merge on their own, so they must all keep the same entry. If each removed a different one, sync would
/// remove both. So the entry with the lowest `entryID` stays, whatever else is in the entries: an ID never changes
/// and the lowest of all is the lowest of any part of them, so no device ever removes it, in any order.
/// The one exception is described at `settleTime`.
@Observable
final class LibraryEntryMerger {
    /// Marks IDs given to entries from versions without `entryID`. If two devices share such an entry, both give
    /// it an ID, and iCloud needs time to settle on one.
    static let backfillPrefix = "m-"
    /// How long a group with only backfilled IDs must stay the same before it's merged. Until then the
    /// duplicates stay in the database, but lists show them once.
    static let settleTime: TimeInterval = 3 * 86_400
    private static let firstSeenKey = "libraryMerge.firstSeen"

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var held: [UUID: CloudFileKey] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: Entries in use

    /// Leaves the entries of a file alone while a screen shows one of them.
    func hold(_ key: CloudFileKey?, token: UUID) { held[token] = key }
    func release(token: UUID) { held[token] = nil }

    // MARK: Merging

    /// Returns how many extra entries were removed.
    @discardableResult
    func run(context: ModelContext, now: Date = .now) -> Int {
        guard let entries = try? context.fetch(FetchDescriptor<MovedVideo>()) else { return 0 }
        for entry in entries where entry.entryID.isEmpty {
            entry.entryID = Self.backfillPrefix + UUID().uuidString
        }

        let firstSeen = defaults.dictionary(forKey: Self.firstSeenKey) as? [String: Date] ?? [:]
        var stillWaiting: [String: Date] = [:]
        var removed = 0
        let heldKeys = Set(held.values)
        for (key, group) in Self.duplicateGroups(in: entries) {
            let ranked = group.sorted(by: Self.comesFirst)
            if Self.isBackfilled(ranked[0]) {
                let signature = ranked.map(\.entryID).joined(separator: "|")
                let since = firstSeen[signature] ?? now
                stillWaiting[signature] = since
                guard now.timeIntervalSince(since) >= Self.settleTime else { continue }
            }
            guard !heldKeys.contains(key), Self.canMerge(ranked) else { continue }
            Self.combine(ranked, into: ranked[0])
            for extra in ranked.dropFirst() {
                context.delete(extra)
                removed += 1
            }
        }
        do {
            if context.hasChanges { try context.save() }
        } catch {
            context.rollback()
            return 0
        }
        defaults.set(stillWaiting, forKey: Self.firstSeenKey)
        return removed
    }

    /// Each device's Photos identifier is needed on that device to know the item is already in the cloud, and each
    /// share link to stop sharing it. An entry has room for one of each, so entries that differ here all stay.
    /// This only ever keeps more entries, so it can't make two devices remove different ones.
    static func canMerge(_ group: [MovedVideo]) -> Bool {
        func distinct(_ path: KeyPath<MovedVideo, String>) -> Int {
            Set(group.map { $0[keyPath: path] }.filter { !$0.isEmpty }).count
        }
        return distinct(\.originalAssetIdentifier) <= 1 && distinct(\.shrunkCopyIdentifier) <= 1 && distinct(\.shareURLString) <= 1
    }

    static func duplicateGroups(in entries: [MovedVideo]) -> [CloudFileKey: [MovedVideo]] {
        var groups: [CloudFileKey: [MovedVideo]] = [:]
        for entry in entries {
            if let key = entry.cloudFileKey { groups[key, default: []].append(entry) }
        }
        return groups.filter { $0.value.count > 1 }
    }

    private static func isBackfilled(_ entry: MovedVideo) -> Bool {
        entry.entryID.isEmpty || entry.entryID.hasPrefix(backfillPrefix)
    }

    /// IDs given when the entry was made come before backfilled ones, then the lowest first.
    private static func comesFirst(_ a: MovedVideo, _ b: MovedVideo) -> Bool {
        let (x, y) = (isBackfilled(a), isBackfilled(b))
        return x == y ? a.entryID < b.entryID : !x
    }

    /// Fills `kept` with the most complete data of the group. Every rule gives the same answer in any order and
    /// when repeated. Unchanged values aren't written, so nothing syncs needlessly.
    private static func combine(_ group: [MovedVideo], into kept: MovedVideo) {
        func set<Value: Equatable>(_ path: ReferenceWritableKeyPath<MovedVideo, Value>, _ value: Value) {
            if kept[keyPath: path] != value { kept[keyPath: path] = value }
        }
        func longest(_ entries: [MovedVideo], _ path: KeyPath<MovedVideo, String>) -> String {
            entries.map { $0[keyPath: path] }.max { ($0.count, $0) < ($1.count, $1) } ?? ""
        }
        for path in [\MovedVideo.originalFilename, \.title, \.placeName, \.keywords, \.remotePath, \.shrunkCopyIdentifier] {
            set(path, longest(group, path))
        }
        set(\.sizeBytes, group.map(\.sizeBytes).max() ?? 0)
        set(\.durationSeconds, group.map(\.durationSeconds).max() ?? 0)
        set(\.pixelWidth, group.map(\.pixelWidth).max() ?? 0)
        set(\.pixelHeight, group.map(\.pixelHeight).max() ?? 0)
        set(\.createdAt, group.compactMap(\.createdAt).min())
        set(\.movedAt, group.map(\.movedAt).min() ?? kept.movedAt)

        // Values that belong together come from one entry.
        let places = group.compactMap { entry in entry.latitude.flatMap { lat in entry.longitude.map { (lat, $0) } } }
        if let place = places.max(by: <) {
            set(\.latitude, place.0)
            set(\.longitude, place.1)
        }
        let shared = group.filter { !$0.shareURLString.isEmpty }
        let permission = longest(shared, \.sharePermissionID)
        set(\.shareURLString, longest(shared, \.shareURLString))
        set(\.sharePermissionID, permission)
        let verified = group.filter(\.isVerified)
        let checksum = longest(verified.isEmpty ? group : verified, \.checksum)
        set(\.checksum, checksum)
        set(\.isVerified, !verified.isEmpty)
        // An entry rebuilt from index.json says "deleted from the phone" without knowing: ask the one that knows.
        let withOriginal = group.filter { !$0.originalAssetIdentifier.isEmpty }
        let deleted = (withOriginal.isEmpty ? group : withOriginal).contains(where: \.deletedFromDevice)
        set(\.originalAssetIdentifier, longest(withOriginal, \.originalAssetIdentifier))
        set(\.deletedFromDevice, deleted)

        // True for an archive copy means its original is never offered for deletion: the safe side.
        set(\.isArchiveCopy, group.contains(where: \.isArchiveCopy))
        set(\.isPhoto, group.contains(where: \.isPhoto))
        set(\.thumbnailJPEG, group.compactMap(\.thumbnailJPEG)
            .max { $0.count == $1.count ? $0.lexicographicallyPrecedes($1) : $0.count < $1.count })
    }

    // MARK: Showing and deleting

    /// Each item once, in the given order, for lists and totals while duplicates haven't been merged.
    /// `prefers` picks between entries of one file, for example the one whose original is in Photos here.
    static func unique(_ entries: [MovedVideo], prefers: (MovedVideo) -> Bool = { _ in false }) -> [MovedVideo] {
        let groups = duplicateGroups(in: entries)
        guard !groups.isEmpty else { return entries }
        let shown = groups.mapValues { group in
            let ranked = group.sorted(by: comesFirst)
            return (ranked.first(where: prefers) ?? ranked[0]).persistentModelID
        }
        return entries.filter { entry in
            guard let key = entry.cloudFileKey, let id = shown[key] else { return true }
            return id == entry.persistentModelID
        }
    }

    /// Every entry for a cloud file. Once the user deletes the file itself, they all go: one left behind would
    /// point to nothing.
    static func entries(for key: CloudFileKey, in context: ModelContext) -> [MovedVideo] {
        let raw = key.account.provider.rawValue, user = key.account.providerUserID, file = key.remoteFileID
        return (try? context.fetch(FetchDescriptor<MovedVideo>(predicate: #Predicate {
            $0.providerRaw == raw && $0.providerUserID == user && $0.remoteFileID == file
        }))) ?? []
    }

    // MARK: iCloud

    /// True for the notice that iCloud finished bringing in changes.
    nonisolated static func isFinishedImport(_ notification: Notification) -> Bool {
        guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
            as? NSPersistentCloudKitContainer.Event else { return false }
        return event.type == .import && event.endDate != nil && event.succeeded
    }
}

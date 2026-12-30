import Foundation

/// Where the iPhone's space goes. Photos and videos are measured; the rest is what's left of the used
/// space, because iOS doesn't tell apps how big other apps are.
nonisolated struct StorageBreakdown: Equatable, Sendable {
    enum Kind: String, CaseIterable, Identifiable, Codable, Sendable {
        case videos, photos, livePhotos, screenshots, other

        var id: String { rawValue }

        var title: String {
            switch self {
            case .videos: String(localized: "Videos")
            case .photos: String(localized: "Photos")
            case .livePhotos: String(localized: "Live Photos")
            case .screenshots: String(localized: "Screenshots")
            case .other: String(localized: "Apps, System and Other")
            }
        }
    }

    struct Part: Identifiable, Equatable, Sendable {
        let kind: Kind
        let bytes: Int64
        var id: Kind { kind }
    }

    let totalBytes: Int64
    let freeBytes: Int64
    let parts: [Part]
    /// Originals that are only in iCloud Photos, so they take no space here.
    let iCloudOnlyBytes: Int64

    init(device: DeviceStorage, videos: [VideoAsset], photos: [PhotoAsset]) {
        var bytes: [Kind: Int64] = [:]
        var iCloudOnly: Int64 = 0
        for video in videos {
            if video.isLocallyAvailable { bytes[.videos, default: 0] += video.sizeBytes } else { iCloudOnly += video.sizeBytes }
        }
        for photo in photos {
            guard photo.isLocallyAvailable else {
                iCloudOnly += photo.sizeBytes
                continue
            }
            bytes[photo.isScreenshot ? .screenshots : photo.isLivePhoto ? .livePhotos : .photos, default: 0] += photo.sizeBytes
        }
        let measured = bytes.values.reduce(0, +)
        bytes[.other] = max(0, device.usedBytes - measured)
        totalBytes = device.totalBytes
        freeBytes = device.availableBytes
        parts = Kind.allCases.compactMap { kind in
            let value = bytes[kind] ?? 0
            return value > 0 ? Part(kind: kind, bytes: value) : nil
        }
        iCloudOnlyBytes = iCloudOnly
    }

    func bytes(_ kind: Kind) -> Int64 { parts.first { $0.kind == kind }?.bytes ?? 0 }
}

/// One day's reading. Older days are never changed.
nonisolated struct StorageSample: Codable, Equatable, Sendable, Identifiable {
    var date: Date
    var usedBytes: Int64
    var totalBytes: Int64
    /// Missing when only the free space could be read (the widget or the background check).
    var parts: [String: Int64]?

    var id: Date { date }

    init(date: Date, breakdown: StorageBreakdown) {
        self.date = date
        usedBytes = max(0, breakdown.totalBytes - breakdown.freeBytes)
        totalBytes = breakdown.totalBytes
        parts = Dictionary(uniqueKeysWithValues: breakdown.parts.map { ($0.kind.rawValue, $0.bytes) })
    }

    init(date: Date, device: DeviceStorage) {
        self.date = date
        usedBytes = device.usedBytes
        totalBytes = device.totalBytes
        parts = nil
    }
}

/// How the used space changed over time, from one reading a day.
nonisolated struct StorageHistory: Codable, Equatable, Sendable {
    static let maximumDays = 400
    var samples: [StorageSample] = []

    /// One reading a day: the latest wins, but a full one isn't replaced by one with only free space.
    mutating func add(_ sample: StorageSample, calendar: Calendar = .current) {
        guard sample.totalBytes > 0 else { return }
        if let index = samples.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: sample.date) }) {
            var merged = sample
            merged.parts = sample.parts ?? samples[index].parts
            samples[index] = merged
        } else {
            samples.append(sample)
        }
        samples.sort { $0.date < $1.date }
        if samples.count > Self.maximumDays { samples.removeFirst(samples.count - Self.maximumDays) }
    }

    struct Growth: Equatable, Sendable {
        /// Can be negative, when space was freed.
        let bytesPerMonth: Int64
        /// Days until the iPhone is full at this pace; nil when it isn't filling up, or not within two years.
        let daysUntilFull: Int?
    }

    /// The trend over the last 90 days (a straight line through the readings). Needs two weeks of them.
    func growth(now: Date = .now) -> Growth? {
        let recent = samples.filter { now.timeIntervalSince($0.date) <= 90 * 86_400 }
        guard let first = recent.first, let last = recent.last, recent.count >= 3,
              last.date.timeIntervalSince(first.date) >= 13 * 86_400 else { return nil }
        let points = recent.map { ($0.date.timeIntervalSince(first.date) / 86_400, Double($0.usedBytes)) }
        let meanX = points.reduce(0) { $0 + $1.0 } / Double(points.count)
        let meanY = points.reduce(0) { $0 + $1.1 } / Double(points.count)
        let spread = points.reduce(0) { $0 + ($1.0 - meanX) * ($1.0 - meanX) }
        guard spread > 0 else { return nil }
        let perDay = points.reduce(0) { $0 + ($1.0 - meanX) * ($1.1 - meanY) } / spread
        var days: Int?
        if perDay > 0 {
            let left = Double(max(0, last.totalBytes - last.usedBytes)) / perDay
            if left <= 730 { days = Int(left.rounded()) }
        }
        return Growth(bytesPerMonth: Int64(perDay * 30), daysUntilFull: days)
    }

    struct Change: Equatable, Sendable {
        let bytes: Int64
        let days: Int
        /// What grew (or shrank) the most, when both readings have the details.
        let main: StorageBreakdown.Kind?
    }

    /// The change since about a week before the last reading (5 to 14 days, closest to 7).
    func recentChange() -> Change? {
        guard let last = samples.last else { return nil }
        func age(_ sample: StorageSample) -> Double { last.date.timeIntervalSince(sample.date) / 86_400 }
        guard let base = samples.filter({ (5...14).contains(age($0)) }).min(by: { abs(age($0) - 7) < abs(age($1) - 7) }) else { return nil }
        let bytes = last.usedBytes - base.usedBytes
        var main: StorageBreakdown.Kind?
        if let new = last.parts, let old = base.parts, bytes != 0 {
            let changes = StorageBreakdown.Kind.allCases.map { ($0, (new[$0.rawValue] ?? 0) - (old[$0.rawValue] ?? 0)) }
            let top = bytes > 0 ? changes.max { $0.1 < $1.1 } : changes.min { $0.1 < $1.1 }
            main = top.flatMap { ($0.1 > 0) == (bytes > 0) && $0.1 != 0 ? $0.0 : nil }
        }
        return Change(bytes: bytes, days: Int(age(base).rounded()), main: main)
    }

    // MARK: Saving

    static func load(from url: URL) -> StorageHistory {
        guard let data = try? Data(contentsOf: url) else { return StorageHistory() }
        return (try? JSONDecoder().decode(StorageHistory.self, from: data)) ?? StorageHistory()
    }

    func save(to url: URL) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

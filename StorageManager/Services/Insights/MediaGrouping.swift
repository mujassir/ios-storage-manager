import Foundation

/// A photo or a video, with just what the space screens need.
nonisolated struct MediaItem: Identifiable, Hashable, Sendable {
    let id: String
    let bytes: Int64
    let date: Date?
    let isVideo: Bool
    let latitude: Double?
    let longitude: Double?
    let filename: String

    init(_ video: VideoAsset) {
        id = video.id
        bytes = video.isLocallyAvailable ? video.sizeBytes : 0
        date = video.creationDate
        isVideo = true
        latitude = video.latitude
        longitude = video.longitude
        filename = video.filename
    }

    init(_ photo: PhotoAsset) {
        id = photo.id
        bytes = photo.isLocallyAvailable ? photo.sizeBytes : 0
        date = photo.creationDate
        isVideo = false
        latitude = photo.latitude
        longitude = photo.longitude
        filename = photo.filename
    }
}

/// Photos and videos that share a month, an album or a place, with the space they take on this iPhone.
nonisolated struct MediaGroup: Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    /// Largest first.
    let items: [MediaItem]
    let bytes: Int64

    init(id: String, title: String, items: [MediaItem]) {
        self.id = id
        self.title = title
        self.items = items.sorted { ($0.bytes, $0.id) > ($1.bytes, $1.id) }
        bytes = items.reduce(0) { $0 + $1.bytes }
    }
}

nonisolated enum MediaGrouper {
    /// Newest year first; items without a date are left out.
    static func years(_ items: [MediaItem], calendar: Calendar = .current) -> [(year: Int, bytes: Int64, months: [MediaGroup])] {
        struct Month: Hashable { let year: Int, month: Int }
        let byMonth = Dictionary(grouping: items.filter { $0.date != nil && $0.bytes > 0 }) { item in
            let parts = calendar.dateComponents([.year, .month], from: item.date!)
            return Month(year: parts.year ?? 0, month: parts.month ?? 0)
        }
        return Dictionary(grouping: byMonth, by: \.key.year).map { year, months in
            let groups = months.sorted { $0.key.month > $1.key.month }.map { month, items in
                MediaGroup(id: "\(month.year)-\(month.month)",
                           title: items[0].date!.formatted(.dateTime.month(.wide).year()), items: items)
            }
            return (year, groups.reduce(0) { $0 + $1.bytes }, groups)
        }
        .sorted { $0.year > $1.year }
    }

    /// Biggest albums first. An item in several albums counts in each.
    static func albums(_ albums: [(id: String, title: String, itemIDs: [String])], items: [MediaItem]) -> [MediaGroup] {
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return albums.map { album in
            MediaGroup(id: album.id, title: album.title, items: album.itemIDs.compactMap { byID[$0] })
        }
        .filter { $0.bytes > 0 }
        .sorted { ($0.bytes, $0.id) > ($1.bytes, $1.id) }
    }

    /// Items within the same tenth of a degree (roughly a town), biggest first. Named later.
    static func places(_ items: [MediaItem], limit: Int = 25) -> [MediaGroup] {
        let groups = Dictionary(grouping: items.filter { $0.latitude != nil && $0.longitude != nil && $0.bytes > 0 }) { item in
            "\(Int((item.latitude! * 10).rounded())),\(Int((item.longitude! * 10).rounded()))"
        }
        return Array(groups.map { MediaGroup(id: $0.key, title: "", items: $0.value) }
            .sorted { ($0.bytes, $0.id) > ($1.bytes, $1.id) }
            .prefix(limit))
    }

    /// Joins neighboring squares that turned out to have the same name; drops the unnamed.
    static func mergedByTitle(_ groups: [MediaGroup]) -> [MediaGroup] {
        Dictionary(grouping: groups.filter { !$0.title.isEmpty }, by: \.title)
            .map { MediaGroup(id: "place-\($0.key)", title: $0.key, items: $0.value.flatMap(\.items)) }
            .sorted { ($0.bytes, $0.id) > ($1.bytes, $1.id) }
    }
}

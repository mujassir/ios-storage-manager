import Foundation
import Observation

/// Scene words for the videos still on the phone ("beach", "water", "child"), so the Videos tab can search
/// what's in them before they're moved. Apple's Vision framework looks at each video's thumbnail on device;
/// nothing leaves the iPhone. Results are saved, so each video is only looked at once.
@Observable
final class SceneIndex {
    private(set) var labels: [String: [String]] = [:]
    /// Videos still waiting to be looked at.
    private(set) var remainingCount = 0

    @ObservationIgnored private let photos: PhotoLibraryService
    @ObservationIgnored private let insights: VideoInsightService
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let fileURL = URL.applicationSupportDirectory.appending(path: "scene-index.json")

    init(photos: PhotoLibraryService, insights: VideoInsightService) {
        self.photos = photos
        self.insights = insights
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([String: [String]].self, from: data) {
            labels = saved
        }
    }

    /// Looks at the videos that haven't been indexed yet, one at a time in the background, and forgets
    /// videos that are no longer in the library. Called after each library scan.
    func update(for videos: [VideoAsset]) {
        let ids = Set(videos.map(\.id))
        let stale = labels.keys.filter { !ids.contains($0) }
        if !stale.isEmpty {
            for id in stale { labels[id] = nil }
            save()
        }
        guard task == nil else { return }
        // Newest first: those are the ones people usually look for.
        let todo = videos.filter { labels[$0.id] == nil }
            .sorted { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
            .map(\.id)
        guard !todo.isEmpty else { return }
        remainingCount = todo.count
        task = Task(priority: .utility) { [weak self] in
            await self?.index(todo)
        }
    }

    private func index(_ ids: [String]) async {
        for (offset, id) in ids.enumerated() {
            if Task.isCancelled { break }
            let thumbnail = await photos.catalogThumbnailJPEG(for: id)
            labels[id] = await insights.searchLabels(for: thumbnail)
            remainingCount = ids.count - offset - 1
            if offset % 25 == 24 { save() }
        }
        save()
        remainingCount = 0
        task = nil
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(labels) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }

    // MARK: Matching

    /// Everyday words people type, mapped to the words Vision uses.
    private static let synonyms: [String: [String]] = [
        "kid": ["child", "baby", "people", "toddler"],
        "kids": ["child", "baby", "people", "toddler"],
        "children": ["child", "baby", "people"],
        "family": ["people", "child", "adult"],
        "sea": ["water", "ocean", "beach", "shore", "wave"],
        "ocean": ["water", "ocean", "sea", "beach", "wave"],
        "swimming": ["swimming", "pool", "water"],
        "swim": ["swimming", "pool", "water"],
        "dog": ["dog", "canine", "puppy"],
        "cat": ["cat", "feline", "kitten"],
        "snow": ["snow", "winter", "ice"],
        "party": ["party", "celebration", "balloon", "cake"],
        "birthday": ["birthday", "cake", "celebration", "candle", "party"],
        "car": ["car", "automobile", "vehicle"],
        "food": ["food", "meal", "dish"],
        "night": ["night", "dark", "sky"],
    ]

    /// True when every word in the search appears in this video's scene words (directly, as a plural, or as a synonym).
    func matches(_ id: String, word: String) -> Bool {
        guard let words = labels[id], !words.isEmpty else { return false }
        let singular = word.count > 3 && word.hasSuffix("s") ? String(word.dropLast()) : word
        let candidates = [word, singular] + (Self.synonyms[word] ?? [])
        return words.contains { label in candidates.contains { label.contains($0) } }
    }
}

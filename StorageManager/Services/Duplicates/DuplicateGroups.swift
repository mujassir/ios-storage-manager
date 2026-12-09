import Foundation
import Accelerate

/// Videos that are copies of each other. One is kept (the best, unless the user picks another); the
/// others can be deleted.
nonisolated struct DuplicateGroup: Identifiable, Equatable, Sendable {
    enum Kind: Sendable {
        /// The same file: same length, resolution, size and content.
        case exact
        /// Look alike frame by frame: re-saved, re-downloaded or trimmed copies.
        case similar
    }

    let kind: Kind
    /// Best first (see `DuplicateGrouper.betterFirst`), so the first is kept by default.
    let videos: [VideoAsset]

    /// Stays the same when the best video changes, so a selection survives a rescan.
    var id: String { videos.map(\.id).sorted().joined(separator: "|") }

    var best: VideoAsset { videos[0] }

    func idsToDelete(keeping keptID: String) -> [String] {
        videos.filter { $0.id != keptID }.map(\.id)
    }

    func savedBytes(keeping keptID: String) -> Int64 {
        videos.filter { $0.id != keptID }.reduce(0) { $0 + $1.sizeBytes }
    }

    var savedBytes: Int64 { savedBytes(keeping: best.id) }
}

/// What the duplicate finder learned about one video, saved so it's only worked out once.
nonisolated struct DuplicateFingerprint: Codable, Sendable, Equatable {
    var modificationDate: Date?
    var sizeBytes: Int64
    /// SHA-256 of the size and the first and last megabyte. Nil until the video needs one (another video
    /// has the same length and resolution) and its file is on this iPhone.
    var contentHash: String?
    /// The file couldn't be read (a slow-motion video, say): don't try again until it changes.
    var hashUnavailable = false
    /// Vision feature prints of a few frames (one, the thumbnail, for iCloud-only videos), as Float32 bytes.
    var prints: [Data] = []
    /// Feature prints were tried (they can fail, as in the Simulator): don't try again until it changes.
    var printsChecked = false

    func isCurrent(for video: VideoAsset) -> Bool {
        modificationDate == video.modificationDate && sizeBytes == video.sizeBytes
    }
}

/// Groups videos into exact copies (same length, resolution and content hash) and look-alikes (frames that
/// match in Vision's feature space). Each video ends up in at most one group, so deleting every group's
/// extras always leaves one copy of everything.
nonisolated enum DuplicateGrouper {
    /// Mean distance between matching frames (unit-length feature prints) under which two videos look alike.
    static let similarityThreshold: Float = 0.35

    /// Videos that could be exact copies of each other: same length (to a tenth of a second) and resolution.
    struct ExactKey: Hashable {
        let tenths: Int
        let width: Int
        let height: Int

        init(_ video: VideoAsset) {
            tenths = Int((video.durationSeconds * 10).rounded())
            width = video.pixelWidth
            height = video.pixelHeight
        }
    }

    /// The videos worth hashing: those sharing their length and resolution with another video.
    static func hashCandidates(in videos: [VideoAsset]) -> [VideoAsset] {
        Dictionary(grouping: videos, by: ExactKey.init).values.filter { $0.count > 1 }.flatMap { $0 }
    }

    /// - Parameters:
    ///   - hashes: video ID → content hash, for the videos that have one.
    ///   - prints: video ID → unit-length feature prints of its frames.
    static func groups(in videos: [VideoAsset], hashes: [String: String], prints: [String: [[Float]]],
                       threshold: Float = similarityThreshold) -> [DuplicateGroup] {
        var sets = DisjointSets(count: videos.count)

        // Exact copies.
        var firstWithHash: [String: Int] = [:]
        for (index, video) in videos.enumerated() {
            guard let hash = hashes[video.id] else { continue }
            let key = "\(hash)-\(video.durationSeconds.rounded(toPlaces: 1))-\(video.pixelWidth)x\(video.pixelHeight)"
            if let first = firstWithHash[key] { sets.union(first, index) } else { firstWithHash[key] = index }
        }

        // Look-alikes. Screen recordings of the same app look alike without being copies, so they only
        // count as exact copies.
        let eligible = videos.indices.filter { !videos[$0].isScreenRecording && !(prints[videos[$0].id] ?? []).isEmpty }
        for (a, b) in similarPairs(eligible.map { videos[$0] }, prints: prints, threshold: threshold) {
            sets.union(eligible[a], eligible[b])
        }

        var members: [Int: [VideoAsset]] = [:]
        for index in videos.indices {
            members[sets.find(index), default: []].append(videos[index])
        }
        return members.values.filter { $0.count > 1 }.map { group in
            let sorted = group.sorted(by: betterFirst)
            let groupHashes = Set(group.map { hashes[$0.id] })
            let isExact = groupHashes.count == 1 && groupHashes.first! != nil
            return DuplicateGroup(kind: isExact ? .exact : .similar, videos: sorted)
        }
        .sorted { $0.kind != $1.kind ? $0.kind == .exact : $0.savedBytes > $1.savedBytes }
    }

    /// Keep best: highest resolution, then longest (the untrimmed one), then the bigger file, then a
    /// favorite, then the oldest (most likely the original).
    static func betterFirst(_ a: VideoAsset, _ b: VideoAsset) -> Bool {
        let pixelsA = a.pixelWidth * a.pixelHeight, pixelsB = b.pixelWidth * b.pixelHeight
        if pixelsA != pixelsB { return pixelsA > pixelsB }
        if abs(a.durationSeconds - b.durationSeconds) >= 0.5 { return a.durationSeconds > b.durationSeconds }
        if a.sizeBytes != b.sizeBytes { return a.sizeBytes > b.sizeBytes }
        if a.isFavorite != b.isFavorite { return a.isFavorite }
        switch (a.creationDate, b.creationDate) {
        case let (x?, y?) where x != y: return x < y
        case (_?, nil): return true
        case (nil, _?): return false
        default: return a.id < b.id
        }
    }

    /// Pairs (indices into `videos`) whose frames match. The shorter video's frames are each matched to the
    /// closest frame of the other, so a trimmed copy matches the part of the original it came from; the pair
    /// looks alike when the mean of those distances is under `threshold`.
    static func similarPairs(_ videos: [VideoAsset], prints: [String: [[Float]]], threshold: Float) -> [(Int, Int)] {
        // Every frame as a row of one matrix, so a block of videos is compared with all others in one multiply.
        let dimension = mostCommonDimension(videos.flatMap { prints[$0.id] ?? [] })
        guard dimension > 0 else { return [] }
        var rows: [Float] = []
        var frameRanges: [Range<Int>] = []
        for video in videos {
            let frames = (prints[video.id] ?? []).filter { $0.count == dimension }
            let start = rows.count / dimension
            for frame in frames { rows.append(contentsOf: frame) }
            frameRanges.append(start..<(start + frames.count))
        }
        let frameCount = rows.count / dimension
        guard frameCount > 1 else { return [] }

        var pairs: [(Int, Int)] = []
        let blockSize = 64
        var dots = [Float]()
        for blockStart in stride(from: 0, to: videos.count, by: blockSize) {
            let blockEnd = min(blockStart + blockSize, videos.count)
            let firstRow = frameRanges[blockStart].lowerBound
            let lastRow = frameRanges[blockEnd - 1].upperBound
            let blockRows = lastRow - firstRow
            guard blockRows > 0 else { continue }
            // dots[r * frameCount + c] = frame (firstRow + r) · frame c
            dots = [Float](repeating: 0, count: blockRows * frameCount)
            rows.withUnsafeBufferPointer { all in
                dots.withUnsafeMutableBufferPointer { out in
                    cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans,
                                Int32(blockRows), Int32(frameCount), Int32(dimension),
                                1, all.baseAddress! + firstRow * dimension, Int32(dimension),
                                all.baseAddress!, Int32(dimension),
                                0, out.baseAddress!, Int32(frameCount))
                }
            }
            for i in blockStart..<blockEnd where !frameRanges[i].isEmpty {
                for j in (i + 1)..<videos.count where !frameRanges[j].isEmpty {
                    guard orientationMatches(videos[i], videos[j]) else { continue }
                    let iShorter = videos[i].durationSeconds <= videos[j].durationSeconds
                    let distance = iShorter
                        ? meanClosest(rows: frameRanges[i], to: frameRanges[j], dots: dots, firstRow: firstRow, frameCount: frameCount)
                        : meanClosest(columns: frameRanges[j], to: frameRanges[i], dots: dots, firstRow: firstRow, frameCount: frameCount)
                    if distance <= threshold { pairs.append((i, j)) }
                }
            }
        }
        return pairs
    }

    /// Mean over the frames in `rows` (in the block) of the distance to the closest frame in `others`.
    private static func meanClosest(rows: Range<Int>, to others: Range<Int>, dots: [Float], firstRow: Int, frameCount: Int) -> Float {
        var total: Float = 0
        for row in rows {
            var best: Float = .infinity
            for column in others {
                best = min(best, distance(dots[(row - firstRow) * frameCount + column]))
            }
            total += best
        }
        return total / Float(rows.count)
    }

    /// Mean over the frames in `columns` of the distance to the closest frame in `others` (in the block).
    private static func meanClosest(columns: Range<Int>, to others: Range<Int>, dots: [Float], firstRow: Int, frameCount: Int) -> Float {
        var total: Float = 0
        for column in columns {
            var best: Float = .infinity
            for row in others {
                best = min(best, distance(dots[(row - firstRow) * frameCount + column]))
            }
            total += best
        }
        return total / Float(columns.count)
    }

    /// Euclidean distance between unit vectors, from their dot product.
    private static func distance(_ dot: Float) -> Float {
        (max(0, 2 - 2 * dot)).squareRoot()
    }

    /// A portrait video isn't a copy of a landscape one.
    private static func orientationMatches(_ a: VideoAsset, _ b: VideoAsset) -> Bool {
        func orientation(_ v: VideoAsset) -> Int {
            let ratio = Double(v.pixelWidth) / Double(max(v.pixelHeight, 1))
            return ratio > 1.1 ? 1 : (ratio < 0.9 ? -1 : 0)
        }
        return orientation(a) == orientation(b)
    }

    private static func mostCommonDimension(_ frames: [[Float]]) -> Int {
        var counts: [Int: Int] = [:]
        for frame in frames { counts[frame.count, default: 0] += 1 }
        return counts.max { $0.value < $1.value }?.key ?? 0
    }

    // MARK: Feature print bytes

    /// Unit length, so distances only depend on direction.
    static func normalized(_ vector: [Float]) -> [Float] {
        let length = vector.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard length > 0 else { return vector }
        return vector.map { $0 / length }
    }

    static func floats(from data: Data) -> [Float] {
        data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    static func data(from floats: [Float]) -> Data {
        floats.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}

/// Union-find over indices.
nonisolated struct DisjointSets {
    private var parent: [Int]

    init(count: Int) {
        parent = Array(0..<count)
    }

    mutating func find(_ index: Int) -> Int {
        var root = index
        while parent[root] != root { root = parent[root] }
        var node = index
        while parent[node] != root {
            let next = parent[node]
            parent[node] = root
            node = next
        }
        return root
    }

    mutating func union(_ a: Int, _ b: Int) {
        let rootA = find(a), rootB = find(b)
        if rootA != rootB { parent[rootB] = rootA }
    }
}

private extension Double {
    nonisolated func rounded(toPlaces places: Int) -> Double {
        let factor = pow(10, Double(places))
        return (self * factor).rounded() / factor
    }
}

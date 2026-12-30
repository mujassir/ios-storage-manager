import Foundation

/// What looking at one photo on the device found out, saved so it's only looked at once.
nonisolated struct PhotoAnalysis: Codable, Equatable, Sendable {
    var modificationDate: Date?
    /// How much fine detail the picture has (variance of its Laplacian). Low means blurry or very plain.
    var sharpness: Double?
    /// Vision's overall look score, −1 to 1. Nil when Vision couldn't run (the Simulator).
    var aestheticScore: Double?
    /// Vision says it's a picture taken to remember something: a receipt, a document, a label.
    var isUtility = false
    /// Feature print as signed bytes, for photos taken close together.
    var print: Data?
    /// The print was asked for, even if Vision couldn't make one.
    var printChecked = false

    static let blurThreshold = 60.0

    /// Both signals have to agree: a clear sky has no detail either, but isn't a bad photo.
    var isBlurry: Bool {
        guard let sharpness, let aestheticScore else { return false }
        return sharpness < Self.blurThreshold && aestheticScore < -0.1 && !isUtility
    }

    func isCurrent(for photo: PhotoAsset) -> Bool { modificationDate == photo.modificationDate }
}

nonisolated enum Sharpness {
    /// Variance of the Laplacian of an 8-bit grayscale picture, row by row. The usual blur measure.
    static func laplacianVariance(_ pixels: [UInt8], width: Int, height: Int) -> Double {
        guard width > 2, height > 2, pixels.count >= width * height else { return 0 }
        var sum = 0.0, squares = 0.0
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                let value = Double(Int(pixels[i - 1]) + Int(pixels[i + 1]) + Int(pixels[i - width]) + Int(pixels[i + width])
                                   - 4 * Int(pixels[i]))
                sum += value
                squares += value * value
            }
        }
        let count = Double((width - 2) * (height - 2))
        let mean = sum / count
        return squares / count - mean * mean
    }
}

/// Feature prints in one signed byte per value: a quarter of the size, and close enough to compare.
nonisolated enum CompactPrint {
    static func encode(_ floats: [Float]) -> Data {
        let peak = floats.reduce(Float(0)) { max($0, abs($1)) }
        guard peak > 0 else { return Data(count: floats.count) }
        return Data(floats.map { UInt8(bitPattern: Int8(($0 / peak * 127).rounded())) })
    }

    /// Distance between the two as unit vectors: 0 is identical, 1.41 unrelated, 2 opposite.
    static func distance(_ a: Data, _ b: Data) -> Double {
        guard a.count == b.count, !a.isEmpty else { return .infinity }
        var dot = 0, lengthA = 0, lengthB = 0
        for (x, y) in zip(a, b) {
            let p = Int(Int8(bitPattern: x)), q = Int(Int8(bitPattern: y))
            dot += p * q
            lengthA += p * p
            lengthB += q * q
        }
        guard lengthA > 0, lengthB > 0 else { return .infinity }
        let cosine = Double(dot) / (Double(lengthA).squareRoot() * Double(lengthB).squareRoot())
        return max(0, 2 - 2 * cosine).squareRoot()
    }
}

/// Photos that look alike and were taken together, or one burst. Best first.
nonisolated struct SimilarPhotoGroup: Identifiable, Equatable, Sendable {
    let photos: [PhotoAsset]
    let isBurst: Bool

    var id: String { photos.map(\.id).sorted().joined(separator: "|") }
    var best: PhotoAsset { photos[0] }

    func idsToDelete(keeping kept: Set<String>) -> [String] {
        photos.map(\.id).filter { !kept.contains($0) }
    }

    func savedBytes(keeping kept: Set<String>) -> Int64 {
        photos.reduce(0) { $0 + (kept.contains($1.id) || !$1.isLocallyAvailable ? 0 : $1.sizeBytes) }
    }

    var savedBytes: Int64 { savedBytes(keeping: [best.id]) }
}

nonisolated enum SimilarPhotoGrouper {
    /// Shots at most this far apart belong to the same moment.
    static let maximumGap: TimeInterval = 60
    /// Feature prints closer than this look alike.
    static let threshold = 0.4
    /// Each photo is compared with this many before it, so a long series stays quick.
    static let window = 12

    /// Runs of photos taken within `maximumGap` of each other. Screenshots and bursts have their own places.
    static func moments(in photos: [PhotoAsset]) -> [[PhotoAsset]] {
        let sorted = photos
            .filter { !$0.isScreenshot && $0.burstID == nil && $0.creationDate != nil }
            .sorted { ($0.creationDate!, $0.id) < ($1.creationDate!, $1.id) }
        var moments: [[PhotoAsset]] = []
        for photo in sorted {
            if let last = moments.last?.last, photo.creationDate!.timeIntervalSince(last.creationDate!) <= maximumGap {
                moments[moments.count - 1].append(photo)
            } else {
                moments.append([photo])
            }
        }
        return moments.filter { $0.count > 1 }
    }

    /// The photos worth a feature print.
    static func candidates(in photos: [PhotoAsset]) -> Set<String> {
        Set(moments(in: photos).joined().map(\.id))
    }

    static func groups(in photos: [PhotoAsset], analyses: [String: PhotoAnalysis]) -> [SimilarPhotoGroup] {
        var groups: [SimilarPhotoGroup] = []

        // Bursts, only where Photos says which one it shows: that one is always kept.
        let bursts = Dictionary(grouping: photos.filter { $0.burstID != nil }, by: { $0.burstID! })
        for burst in bursts.values where burst.count > 1 {
            guard let shown = burst.first(where: \.isBurstRepresentative) else { continue }
            let others = burst.filter { $0.id != shown.id }.sorted { betterFirst($0, $1, analyses) }
            groups.append(SimilarPhotoGroup(photos: [shown] + others, isBurst: true))
        }

        for moment in moments(in: photos) {
            var sets = DisjointSets(count: moment.count)
            for index in moment.indices.dropFirst() {
                guard let print = analyses[moment[index].id]?.print else { continue }
                for other in max(0, index - window)..<index {
                    guard let otherPrint = analyses[moment[other].id]?.print,
                          sameShape(moment[index], moment[other]) else { continue }
                    if CompactPrint.distance(print, otherPrint) <= threshold { sets.union(other, index) }
                }
            }
            var members: [Int: [PhotoAsset]] = [:]
            for index in moment.indices { members[sets.find(index), default: []].append(moment[index]) }
            for group in members.values where group.count > 1 {
                groups.append(SimilarPhotoGroup(photos: group.sorted { betterFirst($0, $1, analyses) }, isBurst: false))
            }
        }
        return groups.sorted { ($0.savedBytes, $0.id) > ($1.savedBytes, $1.id) }
    }

    /// Keep best: a favorite, then Vision's look score (when clearly different), then the sharper one,
    /// then more pixels, then the first taken.
    static func betterFirst(_ a: PhotoAsset, _ b: PhotoAsset, _ analyses: [String: PhotoAnalysis]) -> Bool {
        if a.isFavorite != b.isFavorite { return a.isFavorite }
        // In steps, so the order is the same whichever way round two photos are compared.
        let scoreA = ((analyses[a.id]?.aestheticScore ?? 0) * 10).rounded()
        let scoreB = ((analyses[b.id]?.aestheticScore ?? 0) * 10).rounded()
        if scoreA != scoreB { return scoreA > scoreB }
        let sharpA = analyses[a.id]?.sharpness ?? 0, sharpB = analyses[b.id]?.sharpness ?? 0
        if sharpA != sharpB { return sharpA > sharpB }
        if a.pixels != b.pixels { return a.pixels > b.pixels }
        return (a.creationDate ?? .distantFuture, a.id) < (b.creationDate ?? .distantFuture, b.id)
    }

    private static func sameShape(_ a: PhotoAsset, _ b: PhotoAsset) -> Bool {
        (a.pixelWidth >= a.pixelHeight) == (b.pixelWidth >= b.pixelHeight)
    }
}

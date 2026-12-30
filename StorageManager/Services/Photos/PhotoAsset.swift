import Foundation

/// A photo in the user's Photos library, as plain Sendable values. The scan is saved by ID and modification
/// date, so later scans only read new or edited photos.
nonisolated struct PhotoAsset: Identifiable, Hashable, Codable, Sendable {
    enum Format: String, Codable, Sendable {
        case heic, jpeg, png, raw, gif, other

        init(typeIdentifier: String) {
            let type = typeIdentifier.lowercased()
            if type.contains("heic") || type.contains("heif") || type.contains("avci") {
                self = .heic
            } else if type.contains("jpeg") || type.contains("jpg") {
                self = .jpeg
            } else if type.contains("png") {
                self = .png
            } else if type.contains("raw") || type.contains("dng") {
                self = .raw
            } else if type.contains("gif") {
                self = .gif
            } else {
                self = .other
            }
        }
    }

    let id: String              // PHAsset.localIdentifier
    let filename: String
    let format: Format
    /// Everything stored for this photo: the still, its edits and a Live Photo's video.
    let sizeBytes: Int64
    /// The still image alone, as shown in Photos (the edited version if there is one).
    let stillBytes: Int64
    let pixelWidth: Int
    let pixelHeight: Int
    let creationDate: Date?
    let modificationDate: Date?
    let latitude: Double?
    let longitude: Double?
    let isFavorite: Bool
    /// False when iCloud Photos "Optimize Storage" keeps only a preview on the phone.
    let isLocallyAvailable: Bool
    var isScreenshot = false
    var isLivePhoto = false
    /// Plays as Loop, Bounce or Long Exposure: the effect is the point, so the motion isn't offered for removal.
    var hasLiveEffect = false
    /// Portrait mode: the depth data can't be carried over to a smaller copy.
    var hasDepth = false
    var isPanorama = false
    var burstID: String?
    /// The one Photos shows for its burst.
    var isBurstRepresentative = false
    /// RAW and JPEG (or an audio file) stored together: a copy of just one of them would lose the other.
    var hasSecondOriginal = false

    var pixels: Int { pixelWidth * pixelHeight }
    /// What removing a Live Photo's motion frees.
    var motionBytes: Int64 { isLivePhoto ? max(0, sizeBytes - stillBytes) : 0 }

    func isOlder(thanDays days: Int, now: Date = .now) -> Bool {
        guard let creationDate else { return false }
        return creationDate < now.addingTimeInterval(-Double(days) * 86_400)
    }
}

/// What the Photos section offers to clean up, one screen each.
nonisolated enum PhotoCategory: String, CaseIterable, Identifiable, Sendable {
    case screenshots, live, shrinkable, saved, blurry, documents, move

    var id: String { rawValue }

    /// The two that need the pictures to be looked at first (on the device).
    var needsAnalysis: Bool { self == .blurry || self == .documents }

    /// Which photos belong here. Bursts are left to Similar Photos, which always keeps the one Photos shows.
    func matches(_ photo: PhotoAsset, analysis: PhotoAnalysis? = nil, copies: Set<String> = []) -> Bool {
        guard photo.isLocallyAvailable, photo.burstID == nil else { return false }
        switch self {
        case .screenshots:
            return photo.isScreenshot
        case .live:
            return photo.isLivePhoto && !photo.hasLiveEffect && !photo.hasSecondOriginal && photo.motionBytes > 0
        case .shrinkable:
            return !copies.contains(photo.id) && PhotoShrinkEstimate(photo: photo, preset: .highQuality).isWorthIt
        case .saved:
            return photo.isSavedImage
        case .blurry:
            return !photo.isScreenshot && !photo.isFavorite && analysis?.isBlurry == true
        case .documents:
            return !photo.isScreenshot && !photo.isFavorite && !photo.isSavedImage && analysis?.isUtility == true
        case .move:
            // A Live Photo's video or a second original would be left behind, and the original is deleted.
            return !photo.isLivePhoto && !photo.hasSecondOriginal
        }
    }

    /// What acting on one photo here frees.
    func savedBytes(_ photo: PhotoAsset) -> Int64 {
        switch self {
        case .live: photo.motionBytes
        case .shrinkable: PhotoShrinkEstimate(photo: photo, preset: .highQuality).savedBytes
        default: photo.sizeBytes
        }
    }
}

extension PhotoAsset {
    /// Looks like it came from a chat, the web or another app rather than a camera: no place, not a
    /// screenshot, a web format or a small size, and not a camera's file name.
    nonisolated var isSavedImage: Bool {
        guard !isScreenshot, !isLivePhoto, !isPanorama, !hasDepth, !isFavorite, latitude == nil else { return false }
        if format == .gif { return true }
        guard format == .jpeg || format == .png || format == .other else { return false }
        let stem = (filename as NSString).deletingPathExtension.uppercased()
        let isCameraName = ["IMG_", "DSC", "DCIM", "P_", "GOPR", "DJI_", "_MG_"].contains { stem.hasPrefix($0) }
            && !stem.contains("-WA")
        return pixels > 0 && pixels < 4_500_000 && !isCameraName
    }
}

/// How small a photo gets as a HEIC copy, and whether it's worth making one.
nonisolated enum PhotoShrinkPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Same resolution.
    case highQuality
    /// Up to 12 megapixels.
    case smaller

    var id: String { rawValue }
    static let smallerMaxPixels = 12_200_000

    var title: String {
        switch self {
        case .highQuality: String(localized: "High Quality")
        case .smaller: String(localized: "Smaller")
        }
    }

    /// HEIC encoder quality, 0–1.
    var quality: Double { self == .highQuality ? 0.8 : 0.7 }
    /// Typical HEIC bytes per pixel at that quality.
    var bytesPerPixel: Double { self == .highQuality ? 0.2 : 0.15 }

    /// The longest side of the copy, or nil to keep the resolution.
    func maxSide(width: Int, height: Int) -> Int? {
        guard self == .smaller, width > 0, height > 0, width * height > Self.smallerMaxPixels else { return nil }
        let scale = (Double(Self.smallerMaxPixels) / Double(width * height)).squareRoot()
        return Int((Double(max(width, height)) * scale).rounded())
    }
}

nonisolated struct PhotoShrinkEstimate: Equatable, Sendable {
    static let minimumSaving: Int64 = 1_000_000
    static let minimumFraction = 0.3

    let originalBytes: Int64
    let copyBytes: Int64
    let isEligible: Bool

    var savedBytes: Int64 { max(0, originalBytes - copyBytes) }
    var isWorthIt: Bool { isEligible && Self.isWorthIt(original: originalBytes, copy: copyBytes) }

    static func isWorthIt(original: Int64, copy: Int64) -> Bool {
        original - copy >= minimumSaving && Double(original - copy) >= Double(original) * minimumFraction
    }

    init(photo: PhotoAsset, preset: PhotoShrinkPreset) {
        originalBytes = photo.sizeBytes
        let pixels = preset == .smaller ? min(photo.pixels, PhotoShrinkPreset.smallerMaxPixels) : photo.pixels
        copyBytes = Int64(Double(pixels) * preset.bytesPerPixel)
        // Left out: things a plain HEIC copy can't keep (motion, depth, animation, a second original).
        isEligible = photo.isLocallyAvailable && photo.pixels > 0 && !photo.isLivePhoto && !photo.hasDepth
            && !photo.hasSecondOriginal && photo.format != .gif && photo.format != .other && photo.burstID == nil
    }
}

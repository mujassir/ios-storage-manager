import Foundation

/// The label Shrink writes into every copy's movie metadata: which preset made it. It lives in the file, so it
/// follows the video through iCloud Photos to the user's other devices, and into exports and shares.
/// Reading it needs the file: instant for a video on the iPhone; for an iCloud-only video, once it's downloaded.
nonisolated enum ShrinkMarker {
    /// QuickTime metadata (`mdta`) key. The value is the preset's raw value, e.g. "highQuality".
    static let key = "com.mujassir.offload.shrink"

    /// The preset a copy was made with, from the label's value; nil when the value isn't one Offload wrote.
    static func preset(fromValue value: String?) -> ShrinkPreset? {
        value.flatMap(ShrinkPreset.init(rawValue:))
    }

    /// Why a copy made with `copyPreset` shouldn't be shrunk with `requested`, if so.
    /// A High Quality copy may still go down to Smaller: the drop to 1080p hides the second encode.
    static func repeatReason(copyPreset: ShrinkPreset?, requested: ShrinkPreset) -> ShrinkRepeat? {
        guard let copyPreset else { return nil }
        if copyPreset == .highQuality && requested == .smaller { return nil }
        return .alreadyShrunk(copyPreset)
    }
}

nonisolated enum ShrinkRepeat: Equatable, Sendable {
    /// This video is a copy Shrink made, with this preset.
    case alreadyShrunk(ShrinkPreset)

    var message: String {
        switch self {
        case .alreadyShrunk(.highQuality):
            String(localized: "Already shrunk with High Quality. Choose Smaller to shrink it further.")
        case .alreadyShrunk:
            String(localized: "Already shrunk. Shrinking it again would lower the quality for little gain.")
        }
    }

    var shortMessage: String { String(localized: "Already shrunk, skipped") }
}

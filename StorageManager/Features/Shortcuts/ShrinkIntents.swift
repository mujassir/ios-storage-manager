import AppIntents
import Foundation

nonisolated extension ShrinkPreset: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Shrink Quality"
    static let caseDisplayRepresentations: [ShrinkPreset: DisplayRepresentation] = [
        .highQuality: DisplayRepresentation(title: "High Quality", subtitle: "Same resolution"),
        .smaller: DisplayRepresentation(title: "Smaller", subtitle: "Up to 1080p"),
    ]
}

/// Opens Offload with the Shrink sheet filled in. Encoding needs the app open, and deleting originals
/// needs the user's confirmation, so the shortcut hands over rather than shrinking unseen.
struct ShrinkVideosIntent: AppIntent {
    static let title: LocalizedStringResource = "Shrink Videos"
    static let description = IntentDescription(
        "Opens Offload with your large videos selected for shrinking, largest saving first.",
        categoryName: "Shrink"
    )

    @Parameter(title: "Quality", default: .highQuality)
    var preset: ShrinkPreset

    @Parameter(title: "Larger Than (MB)", description: "0 for any size.", default: 0, inclusiveRange: (0, 100_000))
    var minimumSizeMB: Int

    @Parameter(title: "Older Than (Days)", description: "0 for any age.", default: 0, inclusiveRange: (0, 36_500))
    var olderThanDays: Int

    @Parameter(title: "At Most", description: "0 for no limit.", default: 0, inclusiveRange: (0, 1_000))
    var maximumCount: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Shrink videos with \(\.$preset)") {
            \.$minimumSizeMB
            \.$olderThanDays
            \.$maximumCount
        }
    }

    func perform() async throws -> some IntentResult & OpensIntent {
        let criteria = ShrinkCriteria(preset: preset, minimumSizeMB: minimumSizeMB,
                                      olderThanDays: olderThanDays, maximumCount: maximumCount)
        return .result(opensIntent: OpenURLIntent(criteria.url))
    }
}

/// How much shrinking would save, in bytes, for use in other shortcuts.
struct EstimateShrinkSavingIntent: AppIntent {
    static let title: LocalizedStringResource = "Estimate Shrink Saving"
    static let description = IntentDescription(
        "Returns how many bytes shrinking your large videos would save, picked the same way as Shrink Videos.",
        categoryName: "Shrink"
    )

    @Parameter(title: "Quality", default: .highQuality)
    var preset: ShrinkPreset

    @Parameter(title: "Larger Than (MB)", description: "0 for any size.", default: 0, inclusiveRange: (0, 100_000))
    var minimumSizeMB: Int

    @Parameter(title: "Older Than (Days)", description: "0 for any age.", default: 0, inclusiveRange: (0, 36_500))
    var olderThanDays: Int

    @Parameter(title: "At Most", description: "0 for no limit.", default: 0, inclusiveRange: (0, 1_000))
    var maximumCount: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Estimate saving with \(\.$preset)") {
            \.$minimumSizeMB
            \.$olderThanDays
            \.$maximumCount
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let criteria = ShrinkCriteria(preset: preset, minimumSizeMB: minimumSizeMB,
                                      olderThanDays: olderThanDays, maximumCount: maximumCount)
        let photos = await PhotoLibraryService(recentlyDeleted: RecentlyDeletedTracker())
        let videos = try await photos.scanVideos()
        // Read the labels of the likely picks (file header only), so shrunk copies don't count.
        let unlimited = ShrinkCriteria(preset: preset, minimumSizeMB: minimumSizeMB, olderThanDays: olderThanDays)
        var copyPresets: [String: ShrinkPreset] = [:]
        for video in ShrinkSuggestion(videos: videos, criteria: unlimited, copyPresets: [:]).videos {
            if let copy = await photos.shrinkLabel(for: video.id) { copyPresets[video.id] = copy }
        }
        let suggestion = ShrinkSuggestion(videos: videos, criteria: criteria, copyPresets: copyPresets)
        let dialog: IntentDialog = suggestion.videos.isEmpty
            ? "None of your videos would get much smaller."
            : "Shrinking \(suggestion.videos.count) videos would save about \(ByteFormatting.string(suggestion.savedBytes))."
        return .result(value: Int(suggestion.savedBytes), dialog: dialog)
    }
}

struct OffloadShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ShrinkVideosIntent(),
            phrases: [
                "Shrink my large videos in \(.applicationName)",
                "Shrink videos with \(.applicationName)",
                "\(.applicationName) shrink videos",
            ],
            shortTitle: "Shrink Videos",
            systemImageName: "arrow.down.right.and.arrow.up.left"
        )
        AppShortcut(
            intent: EstimateShrinkSavingIntent(),
            phrases: [
                "How much would \(.applicationName) save by shrinking",
                "Estimate shrink saving in \(.applicationName)",
            ],
            shortTitle: "Estimate Shrink Saving",
            systemImageName: "chart.bar"
        )
    }
}

import SwiftUI

/// Confirms a shrink: how hard to compress, what it should save, and whether to delete the originals.
/// Works with no cloud account.
struct ShrinkSheet: View {
    let videos: [VideoAsset]
    /// Chosen by a link or Shortcuts action; otherwise the last preset used.
    var initialPreset: ShrinkPreset? = nil
    let onStart: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(VideoShrinkService.self) private var shrinker
    @Environment(ShrinkLabels.self) private var labels
    @Environment(PhotoLibraryService.self) private var photos
    @State private var previewing: VideoAsset?
    @AppStorage("shrink.preset") private var preset: ShrinkPreset = .highQuality
    @State private var deleteOriginals = true
    /// Shrink labels read from the selected videos' files: video ID → the preset that made the copy.
    @State private var copyPresets: [String: ShrinkPreset] = [:]
    @State private var isCheckingLabels = true

    private var plan: ShrinkPlan { ShrinkPlan(videos: videos, preset: preset, copyPresets: copyPresets) }
    private var included: [VideoAsset] { videos.filter { plan.isIncluded($0.id) } }
    private var iCloudOnlyCount: Int { included.filter { !$0.isLocallyAvailable }.count }

    var body: some View {
        let plan = plan
        NavigationStack {
            Form {
                Section {
                    estimateHeader(plan)
                }

                Section {
                    ForEach(ShrinkPreset.allCases) { option in
                        Button {
                            preset = option
                        } label: {
                            presetRow(option, isSelected: option == preset)
                        }
                        .accessibilityAddTraits(option == preset ? .isSelected : [])
                    }
                    if let first = included.max(by: { (plan.estimates[$0.id]?.savedBytes ?? 0) < (plan.estimates[$1.id]?.savedBytes ?? 0) }) {
                        Button {
                            previewing = first
                        } label: {
                            Label("Preview a 5-Second Clip", systemImage: "eye")
                        }
                    }
                } header: {
                    Text("Quality")
                } footer: {
                    if included.count > 1 {
                        Text("Previews the video that saves the most. Touch and hold a video below to preview it instead.")
                    }
                }

                Section {
                    Toggle("Delete originals after saving", isOn: $deleteOriginals)
                } footer: {
                    Text(deleteOriginals
                         ? "Each smaller copy is checked before its original is deleted. iOS will ask you to confirm once, and keeps the originals in Recently Deleted for 30 days."
                         : "The smaller copies are added next to the originals. No space is freed until you delete the originals yourself.")
                }

                Section {
                    ForEach(videos) { video in
                        videoRow(video, estimate: plan.estimates[video.id])
                            .contextMenu {
                                Button("Preview", systemImage: "eye") { previewing = video }
                            }
                    }
                } header: {
                    Text("\(videos.count) video\(videos.count == 1 ? "" : "s")")
                } footer: {
                    Text("Shrinking happens on this iPhone. Date, place, favorites and albums are kept, and smaller copies get a dot in your video list. \(ShrinkCalibration.current.isEmpty ? "Estimates get more accurate as you shrink." : "The estimate is adjusted from your past shrinks.")")
                }

                if iCloudOnlyCount > 0 {
                    Section {
                        Label("\(iCloudOnlyCount) of these videos are in iCloud Photos, not on this iPhone. They'll be downloaded first, and shrinking them frees iCloud space rather than space here.", systemImage: "icloud")
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("Shrink Videos")
            .fullScreenCover(item: $previewing) { video in
                ShrinkPreviewView(video: video, preset: preset, photos: photos)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Shrink", role: .confirm) {
                        shrinker.start(included, preset: preset, deleteOriginals: deleteOriginals)
                        dismiss()
                        onStart()
                    }
                    .disabled(included.isEmpty || isCheckingLabels)
                }
            }
            // Finds copies made by an earlier shrink (on any device) from the label in their files.
            .task {
                if let initialPreset { preset = initialPreset }
                var found: [String: ShrinkPreset] = [:]
                for video in videos {
                    if let copyPreset = await labels.check(video) { found[video.id] = copyPreset }
                }
                copyPresets = found
                isCheckingLabels = false
            }
        }
    }

    private func estimateHeader(_ plan: ShrinkPlan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if plan.originalBytes > 0 {
                Text("\(ByteFormatting.string(plan.originalBytes)) → about \(ByteFormatting.string(plan.estimatedBytes))")
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                Text("Saves about \(ByteFormatting.string(plan.savedBytes))")
                    .font(.subheadline)
                    .foregroundStyle(.green)
            } else {
                Text("Nothing to shrink")
                    .font(.title3.weight(.semibold))
                Text("These videos are already shrunk or efficient, or can't be shrunk yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !plan.skippedIDs.isEmpty && plan.originalBytes > 0 {
                Text("\(plan.skippedIDs.count) video\(plan.skippedIDs.count == 1 ? "" : "s") will be skipped.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func presetRow(_ option: ShrinkPreset, isSelected: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(option.title)
                    .font(.body.weight(.medium))
                    // Color.primary, not .primary: inside a list Button, .primary resolves to the tint (blue).
                    .foregroundStyle(Color.primary)
                Text(option.detail)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
    }

    private func videoRow(_ video: VideoAsset, estimate: ShrinkEstimate?) -> some View {
        HStack(spacing: 12) {
            AssetThumbnail(identifier: video.id, side: 44)
                .overlay(alignment: .topTrailing) {
                    if copyPresets[video.id] != nil { ShrunkDot().padding(3) }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(video.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? video.filename)
                    .lineLimit(1)
                if let skipped = plan.shortReasons[video.id] {
                    Text(skipped)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let estimate {
                    Text(rowDetail(video, estimate: estimate))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Spacer(minLength: 0)
        }
        .opacity(plan.isIncluded(video.id) ? 1 : 0.5)
        .accessibilityElement(children: .combine)
    }

    /// "4K, 2.1 GB → 640 MB" (and the new resolution when it changes).
    private func rowDetail(_ video: VideoAsset, estimate: ShrinkEstimate) -> String {
        let from = ShrinkEstimate.resolutionLabel(width: video.pixelWidth, height: video.pixelHeight)
        let to = ShrinkEstimate.resolutionLabel(width: estimate.outputWidth, height: estimate.outputHeight)
        let resolution = from == to ? from : "\(from) → \(to)"
        return "\(resolution), \(ByteFormatting.string(estimate.originalBytes)) → \(ByteFormatting.string(estimate.estimatedBytes))"
    }
}

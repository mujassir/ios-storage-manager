import SwiftUI

struct ShrinkProgressView: View {
    @State private var showCancelConfirmation = false
    @Environment(\.dismiss) private var dismiss
    @Environment(VideoShrinkService.self) private var shrinker
    @Environment(LibraryScanner.self) private var scanner

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let summary = shrinker.summary {
                        ShrinkSummaryView(summary: summary)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ProgressView(value: shrinker.fractionCompleted)
                            Text("\(shrinker.finishedCount) of \(shrinker.jobs.count) · saved \(ByteFormatting.string(shrinker.savedBytesSoFar)) so far")
                                .font(.subheadline).foregroundStyle(.secondary)
                                .monospacedDigit()
                            if let reason = shrinker.pauseReason {
                                Label(reason.message, systemImage: reason.systemImage)
                                    .font(.footnote).foregroundStyle(.orange)
                            }
                            if shrinker.isWaitingToDelete {
                                Label("Confirm deleting the originals. The smaller copies are already in Photos.", systemImage: "trash")
                                    .font(.footnote)
                            } else {
                                Text("Shrinking is fastest with Offload open. Keep your iPhone plugged in for long videos.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section {
                    ForEach(shrinker.jobs) { job in
                        HStack(spacing: 12) {
                            AssetThumbnail(identifier: job.video.id, side: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(job.video.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? job.video.filename)
                                Text(job.state.label)
                                    .font(.caption)
                                    .foregroundStyle(color(for: job.state))
                                    .lineLimit(2)
                            }
                            Spacer()
                            stateIcon(job.state)
                        }
                        .swipeActions {
                            if !job.state.isFinished {
                                Button("Cancel", systemImage: "xmark", role: .destructive) { shrinker.cancel(jobID: job.id) }
                            }
                        }
                        .contextMenu {
                            if !job.state.isFinished {
                                Button("Cancel This Video", systemImage: "xmark.circle", role: .destructive) {
                                    shrinker.cancel(jobID: job.id)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Videos")
                } footer: {
                    if shrinker.isRunning {
                        Text("Swipe left on a video to cancel just that one.")
                    }
                }

                if shrinker.isRunning && shrinker.jobs.contains(where: { !$0.state.isFinished }) {
                    Section {
                        Button("Stop Shrinking", role: .destructive) { showCancelConfirmation = true }
                            .frame(maxWidth: .infinity)
                    } footer: {
                        Text("Smaller copies already saved stay in Photos.")
                    }
                }
            }
            .alert("Stop Shrinking?", isPresented: $showCancelConfirmation) {
                Button("Stop", role: .destructive) { shrinker.cancelAll() }
                Button("Keep Going", role: .cancel) {}
            } message: {
                let left = shrinker.jobs.filter { !$0.state.isFinished }.count
                Text("\(left) video\(left == 1 ? "" : "s") that haven't finished will stay as they are.")
            }
            .navigationTitle(shrinker.isRunning ? "Shrinking Videos" : "Shrink Finished")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    // Closes the screen; a running shrink keeps going. A finished batch is cleared.
                    Button {
                        if !shrinker.isRunning {
                            shrinker.dismiss()
                            Task { await scanner.scan() }
                        }
                        dismiss()
                    } label: {
                        Label("Back", systemImage: "chevron.left").labelStyle(.titleAndIcon)
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
        }
    }

    private func color(for state: VideoShrinkService.JobState) -> Color {
        switch state {
        case .shrunk: .green
        case .failed: .red
        default: .secondary
        }
    }

    @ViewBuilder
    private func stateIcon(_ state: VideoShrinkService.JobState) -> some View {
        switch state {
        case .shrunk: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        case .skipped: Image(systemName: "arrow.uturn.forward.circle").foregroundStyle(.secondary)
        case .cancelled: Image(systemName: "minus.circle").foregroundStyle(.secondary)
        case .waiting: Image(systemName: "clock").foregroundStyle(.secondary)
        default: ProgressView()
        }
    }
}

private struct ShrinkSummaryView: View {
    let summary: VideoShrinkService.Summary

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if summary.deletedOriginals && summary.savedBytes > 0 {
                Text("You saved \(ByteFormatting.string(summary.savedBytes)) 🎉").font(.title2.bold())
            } else {
                Text("\(summary.shrunkCount) video\(summary.shrunkCount == 1 ? "" : "s") shrunk").font(.title2.bold())
            }
            if summary.shrunkCount > 0 {
                Label {
                    Text("Smaller copies are marked with a dot in your video list.")
                } icon: {
                    ShrunkDot()
                }
                .font(.subheadline).foregroundStyle(.secondary)
            }
            if summary.skippedCount > 0 {
                Text("\(summary.skippedCount) skipped: already shrunk, already efficient, or they can't be shrunk yet.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if summary.failedCount > 0 {
                Text("\(summary.failedCount) couldn't be shrunk and \(summary.failedCount == 1 ? "is" : "are") unchanged. Try again from the Storage tab.")
                    .font(.subheadline).foregroundStyle(.red)
            }
            if summary.cancelledCount > 0 {
                Text("\(summary.cancelledCount) stopped before \(summary.cancelledCount == 1 ? "it was" : "they were") shrunk. Resume from the Storage tab.")
                    .font(.subheadline).foregroundStyle(.orange)
            }
            if summary.deletionDeclined {
                Text("The smaller copies are in Photos, but the originals weren't deleted because deletion wasn't confirmed. Delete them from Originals with Smaller Copies on the Storage tab to free \(ByteFormatting.string(summary.savedBytes)).")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if summary.keptOriginals {
                Text("The originals were kept next to the smaller copies. Delete them from Originals with Smaller Copies on the Storage tab to free \(ByteFormatting.string(summary.savedBytes)).")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if summary.deletedOriginals {
                VStack(alignment: .leading, spacing: 6) {
                    Label("One more step to free the space", systemImage: "trash").font(.headline)
                    Text("iOS keeps deleted videos for 30 days. To free the space now, open Photos › Collections › Recently Deleted, tap Select, then Delete All.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button("Open Photos") {
                        if let url = URL(string: "photos-redirect://") { UIApplication.shared.open(url) }
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 4)
    }
}

import SwiftUI

struct TransferProgressView: View {
    @State private var showCancelConfirmation = false
    @Environment(\.dismiss) private var dismiss
    @Environment(TransferEngine.self) private var transfers
    @Environment(LibraryScanner.self) private var scanner
    @Environment(AppSettings.self) private var settings

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let summary = transfers.summary {
                        SummaryView(summary: summary, includesPhotos: transfers.includesPhotos)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ProgressView(value: transfers.fractionCompleted)
                            Text("\(transfers.finishedCount) of \(transfers.jobs.count) · \(ByteFormatting.string(transfers.completedBytes)) of \(ByteFormatting.string(transfers.totalBytes))")
                                .font(.subheadline).foregroundStyle(.secondary)
                            if let reason = transfers.networkWaitReason {
                                NetworkWaitBanner(reason: reason)
                            }
                            if transfers.isPausedForLowPower {
                                Label("Paused while Low Power Mode is on.", systemImage: "battery.25")
                                    .font(.footnote).foregroundStyle(.orange)
                            }
                            if transfers.isWaitingToDelete {
                                Label(transfers.includesPhotos ? "Confirm deleting the uploaded items from your iPhone."
                                      : "Confirm deleting the uploaded videos from your iPhone.", systemImage: "trash")
                                    .font(.footnote)
                            } else {
                                Text("You can leave the app; iOS keeps the move going and shows its progress.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section {
                    ForEach(transfers.jobs) { job in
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
                                Button("Cancel", systemImage: "xmark", role: .destructive) { transfers.cancel(jobID: job.id) }
                            }
                        }
                        .contextMenu {
                            if !job.state.isFinished {
                                Button(job.video.isPhoto ? "Cancel This Photo" : "Cancel This Video", systemImage: "xmark.circle", role: .destructive) {
                                    transfers.cancel(jobID: job.id)
                                }
                            }
                        }
                    }
                } header: {
                    Text(transfers.includesPhotos ? "Items" : "Videos")
                } footer: {
                    if transfers.isRunning {
                        Text(transfers.includesPhotos ? "Swipe left on an item to cancel just that one."
                             : "Swipe left on a video to cancel just that one.")
                    }
                }

                if transfers.isRunning && transfers.jobs.contains(where: { !$0.state.isFinished }) {
                    Section {
                        Button("Cancel Move", role: .destructive) { showCancelConfirmation = true }
                            .frame(maxWidth: .infinity)
                    } footer: {
                        Text(transfers.includesPhotos ? "Items already moved stay in your cloud and Library."
                             : "Videos already moved stay in your cloud and Library.")
                    }
                }
            }
            .alert("Cancel the Move?", isPresented: $showCancelConfirmation) {
                Button("Cancel Move", role: .destructive) { transfers.cancelAll() }
                Button("Keep Moving", role: .cancel) {}
            } message: {
                let left = transfers.jobs.filter { !$0.state.isFinished }.count
                Text(transfers.includesPhotos ? "\(left) items that haven't finished will stay on your iPhone."
                     : "\(left) videos that haven't finished will stay on your iPhone.")
            }
            .navigationTitle(transfers.isRunning ? (transfers.includesPhotos ? "Moving Items" : "Moving Videos") : "Move Finished")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    // Closes the screen; a running move keeps going. A finished batch is cleared.
                    Button {
                        if !transfers.isRunning {
                            transfers.dismiss()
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

    private func color(for state: TransferEngine.JobState) -> Color {
        switch state {
        case .moved: .green
        case .failed: .red
        case .keptOnPhone, .waitingForNetwork: .orange
        default: .secondary
        }
    }

    @ViewBuilder
    private func stateIcon(_ state: TransferEngine.JobState) -> some View {
        switch state {
        case .moved: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        case .keptOnPhone: Image(systemName: "iphone.badge.exclamationmark").foregroundStyle(.orange)
        case .cancelled: Image(systemName: "minus.circle").foregroundStyle(.secondary)
        case .waiting: Image(systemName: "clock").foregroundStyle(.secondary)
        case .waitingForNetwork(let reason):
            Image(systemName: reason.systemImage).foregroundStyle(.orange)
        default: ProgressView()
        }
    }
}

private struct SummaryView: View {
    let summary: TransferEngine.Summary
    let includesPhotos: Bool

    /// "Moved 2 originals to Google Drive, kept smaller copies, saved 1.2 GB".
    private var movedOriginalsTitle: String {
        let count = summary.copiesKept
        let saved = ByteFormatting.string(summary.freedBytes)
        switch (summary.destinationName, summary.freedBytes > 0) {
        case let (cloud?, true):
            return String(localized: "Moved \(count) originals to \(cloud), kept smaller copies, saved \(saved)")
        case let (cloud?, false):
            return String(localized: "Moved \(count) originals to \(cloud), kept smaller copies")
        case (nil, true):
            return String(localized: "Moved \(count) originals, kept smaller copies, saved \(saved)")
        case (nil, false):
            return String(localized: "Moved \(count) originals, kept smaller copies")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if summary.copiesKept > 0 {
                Text(movedOriginalsTitle)
                    .font(.title2.bold())
            } else if summary.freedBytes > 0 {
                Text("You freed \(ByteFormatting.string(summary.freedBytes)) 🎉").font(.title2.bold())
            } else if summary.archivedCount > 0 && summary.archivedCount == summary.movedCount {
                Text("\(summary.archivedCount) videos copied from iCloud").font(.title2.bold())
            } else {
                Text(includesPhotos ? "\(summary.movedCount) items moved" : "\(summary.movedCount) videos moved").font(.title2.bold())
            }
            if summary.archivedCount > 0 {
                Text("\(summary.archivedCount) were only in iCloud Photos. They were copied and are still in Photos and iCloud.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if summary.keptCount > 0 {
                Text("\(summary.keptCount) uploaded but kept on your iPhone because the cloud copy couldn't be verified.")
                    .font(.subheadline).foregroundStyle(.orange)
            }
            if summary.copiesNotMade > 0 {
                Text("\(summary.copiesNotMade) uploaded, but no smaller copy could be made, so the originals were kept on your iPhone.")
                    .font(.subheadline).foregroundStyle(.orange)
            }
            if summary.failedCount > 0 {
                Text("\(summary.failedCount) couldn't be moved and are still on your iPhone.")
                    .font(.subheadline).foregroundStyle(.red)
            }
            if summary.deletionDeclined {
                Text(includesPhotos ? "The items are safe in your cloud, but weren't deleted from your iPhone because deletion wasn't confirmed."
                     : "The videos are safe in your cloud, but weren't deleted from your iPhone because deletion wasn't confirmed.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if summary.deletedFromPhone {
                VStack(alignment: .leading, spacing: 6) {
                    Label("One more step to free the space", systemImage: "trash").font(.headline)
                    Text(includesPhotos ? "iOS keeps deleted items for 30 days. To free the space now, open Photos › Collections › Recently Deleted, tap Select, then Delete All."
                         : "iOS keeps deleted videos for 30 days. To free the space now, open Photos › Collections › Recently Deleted, tap Select, then Delete All.")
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

/// Explains why uploads are waiting and offers the fix when there is one.
struct NetworkWaitBanner: View {
    let reason: NetworkWaitReason
    @Environment(TransferEngine.self) private var transfers

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(reason.message, systemImage: reason.systemImage)
                .font(.footnote)
                .foregroundStyle(.orange)
            switch reason {
            case .wifiOnly:
                Text("The videos stay in the queue and upload as soon as you're on Wi-Fi.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Upload These with Mobile Data") { transfers.allowMobileDataForListedVideos() }
                    .font(.footnote.weight(.semibold))
                Text("Only the videos in this list. Videos you add later still wait for Wi-Fi.")
                    .font(.caption).foregroundStyle(.secondary)
            case .cellularDenied:
                Button("Open iOS Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .font(.footnote.weight(.semibold))
            default:
                EmptyView()
            }
        }
    }
}

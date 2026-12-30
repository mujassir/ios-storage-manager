import SwiftUI
import SwiftData

extension PhotoCategory {
    var title: String {
        switch self {
        case .screenshots: String(localized: "Screenshots")
        case .live: String(localized: "Live Photos")
        case .shrinkable: String(localized: "Large Photos")
        case .saved: String(localized: "Saved Images")
        case .blurry: String(localized: "Blurry Photos")
        case .documents: String(localized: "Receipts and Documents")
        case .move: String(localized: "Move to Cloud")
        }
    }

    var systemImage: String {
        switch self {
        case .screenshots: "camera.viewfinder"
        case .live: "livephoto"
        case .shrinkable: "arrow.down.right.and.arrow.up.left"
        case .saved: "square.and.arrow.down"
        case .blurry: "camera.metering.unknown"
        case .documents: "doc.text.image"
        case .move: "icloud.and.arrow.up"
        }
    }

    /// Said at the top of the category's screen.
    var explanation: String {
        switch self {
        case .screenshots:
            String(localized: "Pick the ones you no longer need.")
        case .live:
            String(localized: "Keep the still photo and remove the short video around it. The still keeps its full quality, date, place and albums.")
        case .shrinkable:
            String(localized: "RAW, very large and older-format photos, saved again as smaller HEIC copies with the same date, place and albums. RAW data and the option to undo edits are lost.")
        case .saved:
            String(localized: "Small images without a place that don't look like they came from your camera, such as ones saved from chats or the web. Check before deleting.")
        case .blurry:
            String(localized: "Photos with little detail that also look poor overall. Check before deleting.")
        case .documents:
            String(localized: "Photos taken to remember something, like receipts, labels and notes. Check before deleting.")
        case .move:
            String(localized: "Photos are copied to your cloud in full quality and checked there before anything is deleted. Live Photos and RAW + JPEG pairs are left out, because part of them would be lost.")
        }
    }
}

/// Everything Offload can do with photos: what takes space, and a screen for each way to free it.
struct PhotosView: View {
    @Binding var selectedTab: AppTab

    @Environment(PhotoScanner.self) private var scanner
    @Environment(PhotoAnalyzer.self) private var analyzer
    @Environment(PhotoCopyService.self) private var copies
    @Environment(StorageSummaries.self) private var summaries
    @Environment(TransferEngine.self) private var transfers
    @Environment(\.modelContext) private var context
    @Query private var moved: [MovedVideo]
    @State private var isDeleting = false

    private var similarGroups: [SimilarPhotoGroup] { analyzer.currentGroups(in: scanner.photos) }

    private var waitingCopies: [PhotoCopyService.Pair] { copies.waitingOriginals(in: scanner.photos) }

    /// Photos verified in a cloud that are still on this iPhone.
    private var verified: [PhotoAsset] {
        let ids = Set(moved.filter { $0.isPhoto && $0.isPendingCleanup }.map(\.originalAssetIdentifier))
        return ids.isEmpty ? [] : scanner.photos.filter { ids.contains($0.id) }
    }

    var body: some View {
        List {
            if scanner.isScanning && scanner.total > 0 {
                Section {
                    ProgressView(value: Double(scanner.processed), total: Double(max(scanner.total, 1))) {
                        Text("Reading your photos…")
                    }
                }
            }
            if !waitingCopies.isEmpty && !copies.isRunning { waitingSection }
            if !verified.isEmpty { verifiedSection }

            Section {
                ForEach([PhotoCategory.screenshots, .saved, .live, .shrinkable, .move]) { categoryRow($0) }
            } header: {
                Text("\(scanner.photos.count) photos · \(ByteFormatting.string(scanner.onPhoneBytes))")
            } footer: {
                Text("Sizes are what you'd free on this iPhone. Photos stored only in iCloud aren't listed.")
            }

            Section {
                if analyzer.isRunning {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Checking photo \(min(analyzer.processed + 1, max(analyzer.total, 1))) of \(analyzer.total)")
                        ProgressView(value: analyzer.fractionCompleted)
                    }
                    Button("Stop", role: .cancel) { analyzer.cancel() }
                } else if !analyzer.hasRun {
                    Button {
                        analyzer.run(photos: scanner.photos, userInitiated: true)
                    } label: {
                        Text("Check My Photos").frame(maxWidth: .infinity)
                    }
                    .disabled(scanner.photos.isEmpty)
                }
                if analyzer.hasRun {
                    NavigationLink {
                        SimilarPhotosView()
                    } label: {
                        row(String(localized: "Similar Photos"), systemImage: "photo.stack",
                            count: similarGroups.reduce(0) { $0 + $1.photos.count - 1 },
                            bytes: similarGroups.reduce(0) { $0 + $1.savedBytes })
                    }
                    .disabled(similarGroups.isEmpty)
                    ForEach([PhotoCategory.blurry, .documents]) { categoryRow($0) }
                }
            } header: {
                Text("Look Closer")
            } footer: {
                Text("Finds similar shots, blurry photos, receipts and documents. Everything is checked on this device, and only new photos are checked again.")
            }
        }
        .readableContentWidth()
        .navigationTitle("Photos")
        .refreshable { await scanner.scan() }
    }

    private func categoryRow(_ category: PhotoCategory) -> some View {
        let totals = summaries.categories[category] ?? .init()
        return NavigationLink {
            PhotoReviewView(category: category, selectedTab: $selectedTab)
        } label: {
            row(category.title, systemImage: category.systemImage, count: totals.count, bytes: totals.bytes)
        }
        .disabled(totals.count == 0)
    }

    private func row(_ title: String, systemImage: String, count: Int, bytes: Int64) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            Text("\(count) · \(ByteFormatting.string(bytes))")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var waitingSection: some View {
        Section {
            Button("Delete \(waitingCopies.count) Originals (Free \(ByteFormatting.string(waitingCopies.reduce(0) { $0 + $1.savedBytes })))") {
                run { try await copies.deleteWaitingOriginals() }
            }
            .disabled(isDeleting)
            Button("Keep Both") { copies.keepOriginals() }
        } header: {
            Text("Originals with smaller copies")
        } footer: {
            Text("The smaller copies are saved in Photos. The originals still take space until you delete them.")
        }
    }

    private var verifiedSection: some View {
        Section {
            Button("Delete \(verified.count) Photos (Free \(ByteFormatting.string(verified.reduce(0) { $0 + $1.sizeBytes })))") {
                run {
                    _ = try await transfers.freeUpVerifiedOriginals(context: context, onDevice: verified.map { VideoAsset(photo: $0) })
                }
            }
            .disabled(isDeleting)
        } header: {
            Text("Ready to free")
        } footer: {
            Text("These photos are safe in your cloud and verified, but still on this iPhone.")
        }
    }

    /// Runs something that asks iOS to delete; declining changes nothing.
    private func run(_ work: @escaping () async throws -> Void) {
        isDeleting = true
        Task {
            try? await work()
            isDeleting = false
        }
    }
}

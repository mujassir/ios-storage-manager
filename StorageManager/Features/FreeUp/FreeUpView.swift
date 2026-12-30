import SwiftUI

/// "Free up 10 GB": what to do, safest first, until the target is reached.
struct FreeUpView: View {
    static let targets: [Int64] = [5, 10, 20, 50]

    /// What each step could free, worked out by the Storage tab.
    let available: [CleanupPlan.Kind: Int64]
    @Binding var selectedTab: AppTab
    /// Steps whose sheet or button lives on the Storage tab.
    let onStart: (CleanupPlan.Kind) -> Void

    @Environment(RecentlyDeletedTracker.self) private var recentlyDeleted
    @AppStorage("freeUp.targetGB") private var targetGB = 10

    var body: some View {
        let plan = CleanupPlan(targetBytes: Int64(targetGB) * 1_000_000_000, available: available)
        List {
            Section {
                Picker("Space to free", selection: $targetGB) {
                    ForEach(Self.targets, id: \.self) { Text(ByteFormatting.string($0 * 1_000_000_000)).tag(Int($0)) }
                }
                .pickerStyle(.segmented)
                if plan.steps.isEmpty {
                    Text("Nothing to suggest right now.").foregroundStyle(.secondary)
                } else if plan.reachesTarget {
                    Label("These steps free about \(ByteFormatting.string(plan.plannedBytes)).", systemImage: "checkmark.circle")
                        .foregroundStyle(.green)
                } else {
                    Label("Everything here frees about \(ByteFormatting.string(plan.plannedBytes)).", systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("I need")
            }
            if !plan.steps.isEmpty {
                Section {
                    ForEach(plan.steps) { row($0) }
                } footer: {
                    Text("Safest first. Sizes are estimates, and nothing is deleted until you confirm it.")
                }
            }
            if !plan.more.isEmpty {
                Section("If you need more") { ForEach(plan.more) { row($0) } }
            }
        }
        .readableContentWidth()
        .navigationTitle("Free Up Space")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func row(_ step: CleanupPlan.Step) -> some View {
        switch step.kind {
        case .recentlyDeleted:
            VStack(alignment: .leading, spacing: 10) {
                label(step)
                RecentlyDeletedButtons()
            }
        case .duplicateVideos:
            NavigationLink { DuplicatesView() } label: { label(step) }
        case .shrinkPhotos:
            NavigationLink { PhotoReviewView(category: .shrinkable, selectedTab: $selectedTab) } label: { label(step) }
        case .livePhotos:
            NavigationLink { PhotoReviewView(category: .live, selectedTab: $selectedTab) } label: { label(step) }
        case .oldScreenshots:
            NavigationLink { PhotoReviewView(category: .screenshots, selectedTab: $selectedTab) } label: { label(step) }
        case .similarPhotos:
            NavigationLink { SimilarPhotosView() } label: { label(step) }
        case .verifiedOriginals, .shrunkOriginals, .shrinkVideos, .moveVideos:
            Button { onStart(step.kind) } label: { label(step) }
        }
    }

    private func label(_ step: CleanupPlan.Step) -> some View {
        HStack(spacing: 12) {
            Image(systemName: step.kind.systemImage).foregroundStyle(.tint).frame(width: 28)
            Text(step.kind.title).foregroundStyle(Color.primary)
            Spacer(minLength: 8)
            Text(ByteFormatting.string(step.bytes)).monospacedDigit().foregroundStyle(Color.secondary)
        }
        .contentShape(.rect)
    }
}

/// Opens Photos, or tells Offload the album was emptied (apps can't see it).
struct RecentlyDeletedButtons: View {
    @Environment(RecentlyDeletedTracker.self) private var recentlyDeleted

    var body: some View {
        HStack {
            Button("Open Photos") {
                if let url = URL(string: "photos-redirect://") { UIApplication.shared.open(url) }
            }
            .buttonStyle(.glass)
            Button("I Emptied It") { recentlyDeleted.markEmptied() }
                .buttonStyle(.glass)
        }
        .font(.subheadline)
    }
}

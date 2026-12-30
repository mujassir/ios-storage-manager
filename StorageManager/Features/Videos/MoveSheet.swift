import SwiftUI
import SwiftData

/// Confirms a move: where to, whether to delete from the phone, and what to expect.
struct MoveSheet: View {
    let videos: [VideoAsset]
    @Binding var selectedTab: AppTab
    let onStart: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AccountManager.self) private var accounts
    @Environment(TransferEngine.self) private var transfers
    @Environment(AppSettings.self) private var settings
    @Query(sort: \LinkedAccount.linkedAt) private var linkedAccounts: [LinkedAccount]

    /// The account the user tapped. Until they tap one, the account with the most free space is used.
    @State private var pickedKey: AccountKey?
    @State private var deleteAfterMove = false
    @AppStorage("move.keepSmallerCopy") private var keepSmallerCopy = false
    @AppStorage("shrink.preset") private var shrinkPreset: ShrinkPreset = .highQuality

    private var connected: [LinkedAccount] { linkedAccounts.filter { accounts.isConnected($0) } }
    private var totalBytes: Int64 { videos.reduce(0) { $0 + $1.sizeBytes } }
    private var iCloudOnly: [VideoAsset] { videos.filter { !$0.isLocallyAvailable } }
    private var iCloudOnlyCount: Int { iCloudOnly.count }
    /// Every video is only in iCloud Photos: this is an archive (copy only), not a move.
    private var isArchive: Bool { !videos.isEmpty && iCloudOnlyCount == videos.count }
    /// Opened from the Photos screens, which never mix in videos.
    private var isPhotos: Bool { videos.contains(where: \.isPhoto) }
    private var keepsCopy: Bool { keepSmallerCopy && !isPhotos }
    /// Streaming the largest iCloud-only video may need up to its whole size on the iPhone for a moment.
    private var spaceNeededToArchive: Int64? {
        guard let largest = iCloudOnly.map(\.sizeBytes).max() else { return nil }
        let free = DeviceStorage.current().availableBytes
        return free > 0 && free < largest + ArchiveSpace.reserveBytes ? largest : nil
    }

    /// The connected account with the most known free space; accounts that don't share it (OneDrive app folder) come last.
    private var accountWithMostSpace: LinkedAccount? {
        connected.max { lhs, rhs in
            freeSpace(of: lhs) ?? -1 < freeSpace(of: rhs) ?? -1
        }
    }

    private var selectedAccount: LinkedAccount? {
        connected.first { $0.accountKey == pickedKey } ?? accountWithMostSpace
    }

    /// nil when the provider doesn't report free space.
    private func freeSpace(of account: LinkedAccount) -> Int64? {
        guard let quota = accounts.quota(for: account), quota.isFreeSpaceKnown else { return nil }
        return quota.freeBytes
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(isPhotos ? "Photos" : "Videos", value: "\(videos.count)")
                    LabeledContent("Total size", value: ByteFormatting.string(totalBytes))
                }

                if connected.isEmpty {
                    Section {
                        Text("Connect a cloud account first.")
                        Button("Go to Clouds") {
                            dismiss()
                            selectedTab = .clouds
                        }
                    }
                } else {
                    Section {
                        ForEach(connected) { account in
                            Button {
                                pickedKey = account.accountKey
                            } label: {
                                destinationRow(account, isSelected: account.accountKey == selectedAccount?.accountKey)
                            }
                            .accessibilityAddTraits(account.accountKey == selectedAccount?.accountKey ? .isSelected : [])
                        }
                        if let selectedAccount, let free = freeSpace(of: selectedAccount), free < totalBytes {
                            Label(isPhotos ? "Not all photos may fit. Ones that don't will stay on your iPhone." : "Not all videos may fit. Ones that don't will stay on your iPhone.", systemImage: "exclamationmark.triangle")
                                .font(.footnote).foregroundStyle(.orange)
                        }
                    } header: {
                        Text("Move to")
                    } footer: {
                        Text(isPhotos ? "Photos are uploaded in full quality to “Offload/Photos” in your cloud."
                             : "Videos are uploaded in original quality to “Offload/Videos” in your cloud.")
                    }

                    if isArchive {
                        Section {
                            Label("These videos are only in iCloud Photos. They're copied to your cloud, and nothing is deleted from Photos or iCloud, so this doesn't free iCloud storage.", systemImage: "icloud.and.arrow.down")
                                .font(.footnote)
                        }
                    } else {
                        Section {
                            if !isPhotos { Toggle("Keep a smaller copy on iPhone", isOn: $keepSmallerCopy) }
                            if keepsCopy {
                                Picker("Copy quality", selection: $shrinkPreset) {
                                    ForEach(ShrinkPreset.allCases) { preset in
                                        Text(preset.title).tag(preset)
                                    }
                                }
                            } else {
                                Toggle("Delete from iPhone after upload", isOn: $deleteAfterMove)
                            }
                        } footer: {
                            Text(isPhotos
                                 ? deleteAfterMove
                                 ? "Each photo is checked against the cloud copy before it's deleted. iOS will ask you to confirm once, and keeps deleted photos in Recently Deleted for 30 days."
                                 : "Photos will be copied to the cloud and kept on your iPhone."
                                 : keepSmallerCopy
                                 ? "The full-quality original goes to your cloud and a smaller HEVC copy stays in Photos in its place. Each original is deleted only after its upload is verified and its copy is saved; iOS asks you to confirm once."
                                 : deleteAfterMove
                                 ? "Each video is checked against the cloud copy before it's deleted. iOS will ask you to confirm once, and keeps deleted videos in Recently Deleted for 30 days."
                                 : "Videos will be copied to the cloud and kept on your iPhone.")
                        }

                        if iCloudOnlyCount > 0 {
                            Section {
                                Label("\(iCloudOnlyCount) of these videos are only in iCloud Photos. They're copied to your cloud and stay in Photos and iCloud: nothing is deleted.", systemImage: "icloud")
                                    .font(.footnote)
                            }
                        }
                    }

                    if iCloudOnlyCount > 0 {
                        Section {
                            Label("Copying from iCloud uses data twice: a download from iCloud and an upload to your cloud.", systemImage: "arrow.up.arrow.down")
                                .font(.footnote).foregroundStyle(.secondary)
                            if let needed = spaceNeededToArchive {
                                Label("Needs up to \(ByteFormatting.string(needed)) free on your iPhone temporarily.", systemImage: "exclamationmark.triangle")
                                    .font(.footnote).foregroundStyle(.orange)
                            }
                        }
                    }

                    if settings.wifiOnly {
                        Section {
                            Label(iCloudOnlyCount > 0
                                  ? "Uploads use Wi-Fi only. Downloads from iCloud follow your Photos settings. You can change this in Settings."
                                  : "Uploads use Wi-Fi only. You can change this in Settings.", systemImage: "wifi")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(isArchive ? "Archive from iCloud" : isPhotos ? "Move Photos" : "Move Videos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isArchive ? "Copy" : "Move", role: .confirm) {
                        guard let selectedAccount else { return }
                        transfers.start(videos, destination: .account(selectedAccount.accountKey),
                                        deleteAfterMove: deleteAfterMove && !isArchive,
                                        keepingCopy: keepsCopy ? shrinkPreset : nil, context: context)
                        dismiss()
                        onStart()
                    }
                    .disabled(selectedAccount == nil)
                }
            }
            .onAppear { deleteAfterMove = settings.deleteAfterMove }
        }
    }

    private func destinationRow(_ account: LinkedAccount, isSelected: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: account.provider.symbolName)
                .font(.title2)
                .foregroundStyle(account.provider.brandColor)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(account.provider.displayName)
                    .font(.body.weight(.medium))
                    // Color.primary, not .primary: inside a list Button, .primary resolves to the tint (blue).
                    .foregroundStyle(Color.primary)
                Text(account.email)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                Text(freeSpace(of: account).map { "\(ByteFormatting.string($0)) free" } ?? "Free space not shared")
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
}

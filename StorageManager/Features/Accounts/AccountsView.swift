import SwiftUI
import SwiftData

struct AccountsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(AccountManager.self) private var accounts
    @Environment(TransferEngine.self) private var transfers
    @Query(sort: \LinkedAccount.linkedAt) private var linkedAccounts: [LinkedAccount]
    @Query private var entries: [MovedVideo]
    private var movedVideos: [MovedVideo] { LibraryEntryMerger.unique(entries) }

    @State private var busyProvider: ProviderKind?
    @State private var errorMessage: String?
    @State private var accountToDisconnect: LinkedAccount?
    @State private var removeError: String?
    @Environment(ShrinkRouter.self) private var shrinkRouter
    @State private var showsAddOptions = false

    /// With no account yet there's nothing else on this screen, so the options are always shown.
    private var showsAddOptionsList: Bool { showsAddOptions || linkedAccounts.isEmpty }

    private var totalFree: Int64 {
        linkedAccounts.filter { accounts.isConnected($0) }.compactMap { accounts.quota(for: $0)?.freeBytes }.reduce(0, +)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroller in
            List {
                if !linkedAccounts.isEmpty {
                    Section {
                        ForEach(linkedAccounts) { account in
                            AccountRow(
                                account: account,
                                isConnected: accounts.isConnected(account),
                                quota: accounts.quota(for: account),
                                videoCount: movedVideos.filter { $0.accountKey == account.accountKey }.count,
                                isBusy: busyProvider == account.provider,
                                canRemove: !transfers.isRunning,
                                reconnect: { connect(account.provider, reconnecting: account) },
                                remove: { accountToDisconnect = account }
                            )
                            .swipeActions {
                                Button("Remove", systemImage: "trash", role: .destructive) { accountToDisconnect = account }
                                    .disabled(transfers.isRunning)
                            }
                            .contextMenu {
                                Button("Remove Account", systemImage: "trash", role: .destructive) { accountToDisconnect = account }
                                    .disabled(transfers.isRunning)
                            }
                        }
                    } header: {
                        Text("Your Cloud Accounts")
                    } footer: {
                        Text("\(ByteFormatting.string(totalFree)) free in total. Sign-in tokens stay on this iPhone only; they are never synced or sent to us.")
                    }
                }

                if linkedAccounts.isEmpty {
                    Section {
                        Button {
                            shrinkRouter.open()
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("No cloud? Shrink instead")
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(Color.primary)
                                    Text("Make smaller copies of large videos on this iPhone and keep them in Photos.")
                                        .font(.caption)
                                        .foregroundStyle(Color.secondary)
                                }
                            } icon: {
                                Image(systemName: "arrow.down.right.and.arrow.up.left")
                            }
                        }
                    }
                }

                Section {
                    Button {
                        guard !linkedAccounts.isEmpty else { return }
                        withAnimation { showsAddOptions.toggle() }
                        // The button is often at the bottom of the screen: bring the new rows into view.
                        if showsAddOptions, let last = ProviderKind.allCases.last {
                            Task {
                                try? await Task.sleep(for: .milliseconds(150))
                                withAnimation { scroller.scrollTo(last, anchor: .bottom) }
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.tint)
                                .accessibilityHidden(true)
                            Text("Add a Cloud Account")
                                .font(.body.weight(.medium))
                                .foregroundStyle(Color.primary)
                            Spacer()
                            if !linkedAccounts.isEmpty {
                                Image(systemName: "chevron.down")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.secondary)
                                    .rotationEffect(.degrees(showsAddOptions ? 180 : 0))
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .accessibilityValue(linkedAccounts.isEmpty ? "" : (showsAddOptions ? "Expanded" : "Collapsed"))

                    if showsAddOptionsList {
                        ForEach(ProviderKind.allCases) { kind in
                            Button {
                                connect(kind, reconnecting: nil)
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: kind.symbolName)
                                        .font(.title2)
                                        .foregroundStyle(kind.brandColor)
                                        .frame(width: 36)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(kind.displayName)
                                            .font(.body.weight(.medium))
                                            // Color.primary, not .primary: inside a list Button, .primary resolves to the tint (blue).
                                            .foregroundStyle(Color.primary)
                                        Text(kind.freeTierDescription)
                                            .font(.caption)
                                            .foregroundStyle(Color.secondary)
                                    }
                                    Spacer()
                                    if busyProvider == kind { ProgressView() }
                                }
                                .contentShape(.rect)
                            }
                            .disabled(busyProvider != nil)
                            .id(kind)
                        }
                    }
                } footer: {
                    Text("Offload only gets access to its own folder (OneDrive, Dropbox, pCloud) or files it creates (Google Drive). It can't see your other files.")
                }
            }
            }
            .readableContentWidth()
            .navigationTitle("Clouds")
            .refreshable { await accounts.refreshAllQuotas(linkedAccounts) }
            .alert("Couldn't Connect", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            // An alert, not a confirmation dialog: on iOS 26 the dialog becomes a popover with an arrow over the card.
            .alert(
                "Remove \(accountToDisconnect?.provider.displayName ?? "") Account?",
                isPresented: Binding(get: { accountToDisconnect != nil }, set: { if !$0 { accountToDisconnect = nil } }),
                presenting: accountToDisconnect
            ) { account in
                Button("Remove Account", role: .destructive) { remove(account, removingLibraryEntries: false) }
                if libraryCount(for: account) > 0 {
                    Button("Remove Account and Videos from Library", role: .destructive) {
                        remove(account, removingLibraryEntries: true)
                    }
                }
                Button("Cancel", role: .cancel) { accountToDisconnect = nil }
            } message: { account in
                Text(libraryCount(for: account) == 0
                     ? "Offload signs out of \(account.email) on this iPhone. Files in \(account.provider.displayName) aren't touched."
                     : "Offload signs out of \(account.email) on this iPhone. Your videos stay in \(account.provider.displayName) either way. Keep them in your library to play and restore them again after reconnecting.")
            }
            .alert("Couldn't Remove Account", isPresented: Binding(get: { removeError != nil }, set: { if !$0 { removeError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(removeError ?? "")
            }
        }
    }

    private func libraryCount(for account: LinkedAccount) -> Int {
        movedVideos.filter { $0.accountKey == account.accountKey }.count
    }

    private func remove(_ account: LinkedAccount, removingLibraryEntries: Bool) {
        accountToDisconnect = nil
        do {
            try accounts.disconnect(account, removingLibraryEntries: removingLibraryEntries, context: context)
        } catch {
            removeError = error.localizedDescription
        }
    }

    private func connect(_ kind: ProviderKind, reconnecting existing: LinkedAccount?) {
        busyProvider = kind
        Task {
            defer { busyProvider = nil }
            do {
                try await accounts.connect(kind, reconnecting: existing, presenter: webAuthenticationSession.presenter, context: context)
                if existing == nil { withAnimation { showsAddOptions = false } }
            } catch let error where !error.isUserCancelledSignIn {
                errorMessage = error.localizedDescription
            } catch {}
        }
    }
}

struct AccountRow: View {
    let account: LinkedAccount
    let isConnected: Bool
    let quota: StorageQuota?
    let videoCount: Int
    let isBusy: Bool
    let canRemove: Bool
    let reconnect: () -> Void
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: account.provider.symbolName)
                    .font(.title2)
                    .foregroundStyle(account.provider.brandColor)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.provider.displayName).font(.headline)
                    Text(account.email).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if isBusy {
                    ProgressView()
                } else if !isConnected {
                    Button("Reconnect", action: reconnect).buttonStyle(.glassProminent)
                }
                Menu {
                    Button("Remove Account", systemImage: "trash", role: .destructive, action: remove)
                        .disabled(!canRemove)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Options for \(account.provider.displayName)")
            }
            if let quota, quota.isFreeSpaceKnown {
                UsageBar(used: quota.usedBytes, total: quota.totalBytes)
            }
            HStack {
                if let quota {
                    Text(quota.isFreeSpaceKnown
                         ? "\(ByteFormatting.string(quota.freeBytes)) free of \(ByteFormatting.string(quota.totalBytes))"
                         : "\(ByteFormatting.string(quota.usedBytes)) used by Offload")
                }
                Spacer()
                Text("\(videoCount) videos")
            }
            .font(.caption).foregroundStyle(.secondary)
            if let quota, !quota.isFreeSpaceKnown {
                Text("\(account.provider.displayName) only shares free space with apps that can read all your files. Offload can only see its own folder.")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }
}

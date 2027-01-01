import SwiftUI
import SwiftData

struct SettingsView: View {
    let iCloudStatus: ICloudStatus

    @Environment(AppSettings.self) private var settings
    @Environment(ReviewPromptTracker.self) private var reviewPrompt
    @Environment(VideoInsightService.self) private var insights
    @Environment(AccountManager.self) private var accounts
    @Environment(AutoMoveService.self) private var autoMove
    @Environment(AutoShrinkService.self) private var autoShrink
    @Environment(AppLock.self) private var appLock
    @Environment(StorageWatch.self) private var storageWatch
    @State private var notificationsOff = false
    @Environment(\.modelContext) private var context
    @Query private var linkedAccounts: [LinkedAccount]

    @State private var rebuildMessage: String?
    @State private var isRebuilding = false
    @State private var showingWhatsNew = false
    @State private var isCheckingForUpdates = false
    @State private var updateOutcome: UpdateCheck.Outcome?
    @State private var updateCheckFailed = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        AutoMoveRulesView()
                    } label: {
                        LabeledContent("Auto-Move Rules", value: autoMove.hasEnabledRules ? String(localized: "On") : String(localized: "Off"))
                    }
                    NavigationLink {
                        AutoShrinkSettingsView()
                    } label: {
                        LabeledContent("Overnight Shrink", value: autoShrink.rule.isEnabled ? String(localized: "On") : String(localized: "Off"))
                    }
                } header: {
                    Text("Automation")
                } footer: {
                    Text("Move matching videos to your cloud, or shrink them on your iPhone, overnight while it's charging.")
                }

                Section {
                    Picker("Preview Clip", selection: $settings.previewClipSeconds) {
                        ForEach(AppSettings.previewClipChoices, id: \.self) { seconds in
                            Text("\(seconds) seconds").tag(seconds)
                        }
                    }
                } header: {
                    Text("Shrink")
                } footer: {
                    Text("How long the clip is when you preview a quality before shrinking. A 5-second clip is ready sooner.")
                }

                Section {
                    Picker("Warn Me Below", selection: lowStorageBinding) {
                        Text("Off").tag(0)
                        ForEach(LowSpace.choicesGB, id: \.self) { gigabytes in
                            Text(ByteFormatting.string(Int64(gigabytes) * 1_000_000_000)).tag(gigabytes)
                        }
                    }
                    if notificationsOff {
                        Text("Allow notifications for Offload in iPhone Settings to get this warning.")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                } header: {
                    Text("Low Storage Warning")
                } footer: {
                    Text("Offload checks in the background when iOS allows it, usually about once a day, and warns you at most once a week.")
                }

                Section {
                    Picker("Appearance", selection: $settings.appearance) {
                        ForEach(AppAppearance.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.large)
                    // Tighter than a normal row: the segments already have their own height.
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("System follows your iPhone's Light or Dark setting.")
                }

                if UIDevice.current.userInterfaceIdiom == .pad {
                    Section {
                        Picker("Tab Bar", selection: $settings.tabBarPosition) {
                            ForEach(TabBarPosition.allCases) { option in
                                Text(option.title).tag(option)
                            }
                        }
                        .pickerStyle(.segmented)
                        .controlSize(.large)
                        .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    } header: {
                        Text("Tab Bar")
                    } footer: {
                        Text("At the top, the tabs can open as a sidebar. At the bottom, they're within reach of your thumbs.")
                    }
                }

                Section {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        HStack {
                            LabeledContent("Language", value: Self.currentLanguageName)
                            Image(systemName: "arrow.up.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(.primary)
                    .accessibilityHint("Opens iOS Settings")
                } footer: {
                    Text("Opens Offload in iPhone Settings. Tap Language there to pick English or Arabic.")
                }

                Section {
                    Toggle(isOn: lockBinding) {
                        Label("Require \(appLock.method.title)", systemImage: appLock.method.systemImage)
                    }
                    .disabled(!appLock.isAvailable || appLock.isAuthenticating)
                } header: {
                    Text("Security")
                } footer: {
                    Text(appLock.isAvailable
                         ? "Ask for \(appLock.method.title) when you open Offload. Moves keep running in the background while it's locked."
                         : "Set a passcode in the Settings app to lock Offload.")
                }

                Section {
                    Toggle("Upload on Wi-Fi only", isOn: $settings.wifiOnly)
                    Toggle("Pause in Low Power Mode", isOn: $settings.pauseOnLowPower)
                    Toggle("Delete from iPhone after upload", isOn: $settings.deleteAfterMove)
                } header: {
                    Text("Moving Videos")
                } footer: {
                    Text("A video is only deleted after the cloud copy is verified.")
                }

                Section {
                    Toggle("Smart titles and search", isOn: $settings.useAppleIntelligence)
                    LabeledContent("Apple Intelligence", value: insights.availabilityDescription)
                } header: {
                    Text("On-Device Intelligence")
                } footer: {
                    Text("Titles and search run entirely on your iPhone with Apple Intelligence. Nothing is sent to a server.")
                }

                Section {
                    LabeledContent("iCloud sync", value: iCloudStatus == .available ? String(localized: "On") : String(localized: "Off"))
                    Button {
                        Task { await rebuild() }
                    } label: {
                        HStack {
                            Text("Rebuild Library from Clouds")
                            if isRebuilding { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(isRebuilding)
                    if let rebuildMessage {
                        Text(rebuildMessage).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Library")
                } footer: {
                    Text("Your library list syncs through your private iCloud. A copy is also kept in each cloud account, so it can be rebuilt if needed.")
                }

                Section {
                    if reviewPrompt.showsRateRow {
                        // The store page, not requestReview(): iOS may show nothing for that on a tap.
                        Link(destination: AppConfig.writeReviewURL) {
                            HStack {
                                Text("Rate Offload").foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .accessibilityHint("Opens in the App Store")
                    }
                    Button {
                        showingWhatsNew = true
                    } label: {
                        Text("What's New").foregroundStyle(.primary)
                    }
                    NavigationLink("More from Mujassir") { MoreAppsView() }
                    NavigationLink("Privacy") { PrivacyView() }
                    Link(destination: AppConfig.termsURL) {
                        HStack {
                            Text("Terms of Service").foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .accessibilityHint("Opens in Safari")
                    Button {
                        reviewPrompt.markFeedbackProvided()
                        UIApplication.shared.open(AppConfig.feedbackURL)
                    } label: {
                        HStack {
                            Text("Send Feedback").foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "envelope")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Button {
                        Task { await checkForUpdates() }
                    } label: {
                        HStack {
                            Text("Check for Updates").foregroundStyle(.primary)
                            Spacer()
                            if isCheckingForUpdates {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.down.circle")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .disabled(isCheckingForUpdates)
                    LabeledContent("Version", value: Self.appVersionLabel)
                }
            }
            .alert(updateAlertTitle, isPresented: updateAlertBinding) {
                if case .available(_, _, let storeURL) = updateOutcome {
                    Button("Update") { openURL(storeURL) }
                    Button("Not Now", role: .cancel) {}
                } else {
                    Button("OK", role: .cancel) {}
                }
            } message: {
                Text(updateAlertMessage)
            }
            .readableContentWidth()
            .navigationTitle("Settings")
            .sheet(isPresented: $showingWhatsNew) {
                WhatsNewView { showingWhatsNew = false }
            }
        }
    }

    private var lowStorageBinding: Binding<Int> {
        Binding(get: { storageWatch.limitGB }, set: { value in
            Task { notificationsOff = !(await storageWatch.setLimit(value)) }
        })
    }

    /// Flipping the toggle asks for Face ID first; the switch only moves if that succeeds.
    private var lockBinding: Binding<Bool> {
        Binding(
            get: { settings.requireBiometricUnlock },
            set: { newValue in Task { await appLock.setEnabled(newValue) } }
        )
    }

    /// Marketing version plus build, e.g. "1.0 (4)".
    private func checkForUpdates() async {
        isCheckingForUpdates = true
        defer { isCheckingForUpdates = false }
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        do {
            updateOutcome = try await UpdateCheck.check(bundleID: AppConfig.bundleID, current: current,
                                                        region: Locale.current.region?.identifier)
        } catch {
            updateCheckFailed = true
        }
    }

    private var updateAlertBinding: Binding<Bool> {
        Binding(get: { updateOutcome != nil || updateCheckFailed },
                set: { if !$0 { updateOutcome = nil; updateCheckFailed = false } })
    }

    private var updateAlertTitle: String {
        switch updateOutcome {
        case .available(let version, _, _): String(localized: "Offload \(version) Is Available")
        case .upToDate: String(localized: "You're Up to Date")
        case .notListed: String(localized: "Not in the App Store Here")
        case nil: String(localized: "Couldn't Check for Updates")
        }
    }

    private var updateAlertMessage: String {
        switch updateOutcome {
        case .available(_, let current, _): String(localized: "You have version \(current). Update from the App Store to get the latest features and fixes.")
        case .upToDate(let current): String(localized: "Offload \(current) is the latest version.")
        case .notListed: String(localized: "Offload isn't available in the App Store in your region yet.")
        case nil: String(localized: "Check your internet connection and try again.")
        }
    }

    /// The language Offload is showing, in that language (e.g. "العربية").
    private static var currentLanguageName: String {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        return Locale(identifier: code).localizedString(forLanguageCode: code)?.localizedCapitalized ?? code
    }

    private static var appVersionLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if let build, !build.isEmpty { return "\(version) (\(build))" }
        return version
    }

    private func rebuild() async {
        isRebuilding = true
        defer { isRebuilding = false }
        var added = 0
        var failures = 0
        for account in linkedAccounts where accounts.isConnected(account) {
            do {
                added += try await accounts.importManifest(for: account, context: context)
            } catch {
                failures += 1
            }
        }
        rebuildMessage = failures > 0
            ? String(localized: "Added \(added) videos. \(failures) accounts couldn't be read.")
            : String(localized: "Library is up to date. Added \(added) videos.")
    }
}

struct PrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Group {
                    Text("Your videos go straight to your cloud").font(.headline)
                    Text("Offload uploads videos directly from your iPhone to the cloud accounts you connect. There is no Offload server, and the developer never receives your videos, photos, or account details.")
                    Text("Sign-in stays on your iPhone").font(.headline)
                    Text("Sign-in tokens are stored in this iPhone's Keychain, marked “this device only”. They are not synced to iCloud, not included in backups, and never leave the device. Disconnecting an account deletes them.")
                    Text("Your library list is in your iCloud").font(.headline)
                    Text("The list of moved videos (titles, dates, sizes, small thumbnails) is kept in your private iCloud database, which only you can access, plus a copy in each cloud account.")
                    Text("Intelligence runs on-device").font(.headline)
                    Text("Scene labels, titles and search use Apple's on-device Vision and Apple Intelligence models. Place names are looked up with Apple Maps.")
                    Text("Limited access").font(.headline)
                    Text("On OneDrive, Dropbox and pCloud the app can only use its own app folder. On Google Drive it can only see files it created.")
                    Text("No tracking").font(.headline)
                    Text("Offload has no analytics, ads or third-party SDKs, and no account with Offload. Nothing is sent to the developer.")
                    Link("Read the full privacy policy", destination: AppConfig.privacyPolicyURL)
                    Link("Terms of Service", destination: AppConfig.termsURL)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
        }
        .navigationTitle("Privacy")
    }
}

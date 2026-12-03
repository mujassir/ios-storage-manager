import SwiftUI

/// Highlights shown once after an update. To announce a release, add features here and bump `edition`;
/// people who've already seen this edition won't see it again, and new installs skip it.
enum WhatsNew {
    struct Feature: Identifiable {
        let symbol: String
        let title: String
        let text: String
        var id: String { title }
    }

    static let edition = 2

    static let features: [Feature] = [
        Feature(symbol: "cloud", title: "Offload to pCloud",
                text: "Connect a pCloud account in Accounts and move videos there, alongside Google Drive, OneDrive and Dropbox."),
        Feature(symbol: "faceid", title: "Lock Offload with Face ID",
                text: "Keep your videos and cloud accounts private. Turn it on in Settings › Security."),
    ]
}

struct WhatsNewView: View {
    let onContinue: () -> Void

    /// Marketing version, e.g. "1.0.1".
    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    VStack(spacing: 6) {
                        Text("What's New in Offload")
                            .font(.largeTitle.bold())
                        Text("Version \(Self.version)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
                    .padding(.top, 48)

                    ForEach(WhatsNew.features) { feature in
                        HStack(alignment: .top, spacing: 16) {
                            Image(systemName: feature.symbol)
                                .font(.system(size: 32))
                                .foregroundStyle(.tint)
                                .frame(width: 44)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(feature.title).font(.headline)
                                Text(feature.text).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 32)
            }

            Button(action: onContinue) {
                Text("Continue")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }
}

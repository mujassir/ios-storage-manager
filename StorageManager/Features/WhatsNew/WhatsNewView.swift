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

    static let edition = 3

    static let features: [Feature] = [
        Feature(symbol: "arrow.down.right.and.arrow.up.left", title: "Shrink large videos",
                text: "Make smaller copies of big videos right on your iPhone, no cloud account needed. Preview the quality first, and keep the full-quality original in your cloud if you like."),
        Feature(symbol: "moon.stars", title: "Shrink overnight",
                text: "Turn on Overnight Shrink in Settings and Offload shrinks matching videos while your iPhone charges. Free the space with one tap in the morning."),
        Feature(symbol: "square.on.square", title: "Shortcuts and tidy-ups",
                text: "Ask Siri to shrink your large videos, and find originals kept next to their smaller copies on the Storage tab."),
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

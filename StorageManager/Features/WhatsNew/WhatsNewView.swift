import SwiftUI

/// Highlights shown once after an update. To announce a release, bump `edition` and add its features with
/// that edition, newest first. People see every feature added since the edition they last saw (so someone
/// skipping a version still hears about it); new installs skip them all.
enum WhatsNew {
    struct Feature: Identifiable {
        /// The edition that announced it.
        let edition: Int
        let symbol: String
        let title: String
        let text: String
        /// Shown only on iPad, for iPad-only changes.
        var iPadOnly = false
        var id: String { title }
    }

    static let edition = 8

    /// Newest first.
    static let features: [Feature] = [
        // 1.4.5: photos and storage
        Feature(edition: 8, symbol: "photo.stack", title: String(localized: "Clean up photos too"),
                text: String(localized: "Find old screenshots, similar shots, blurry photos and saved images. Turn Live Photos into stills, shrink large photos, or move photos to your cloud.")),
        Feature(edition: 8, symbol: "chart.bar.xaxis", title: String(localized: "See where your space goes"),
                text: String(localized: "Storage Details shows what videos, photos and screenshots take, by month, album and place, and how fast your storage fills up.")),
        Feature(edition: 8, symbol: "sparkles", title: String(localized: "A plan to free up space"),
                text: String(localized: "Say how much you need, and Offload lists what to do, safest first. You can also get a warning before your storage runs out.")),
        // 1.4.3: iCloud archive
        Feature(edition: 7, symbol: "icloud.and.arrow.down", title: String(localized: "Copy videos from iCloud"),
                text: String(localized: "Videos stored only in iCloud Photos now have their own list on the Videos tab. Copy them to your other cloud as an archive; nothing is deleted from Photos or iCloud.")),
        // Duplicates
        Feature(edition: 6, symbol: "square.on.square.dashed", title: String(localized: "Find duplicate videos"),
                text: String(localized: "Offload finds exact copies and look-alikes, like trimmed, re-saved or re-downloaded videos, and keeps the best one. Review them on the Storage tab; nothing is deleted until you confirm.")),
        // 1.4.1
        Feature(edition: 5, symbol: "ipad.landscape", title: String(localized: "Made for the big screen"),
                text: String(localized: "Lists and cards now sit at a comfortable width on iPad instead of stretching edge to edge, and Offload talks about your iPad, not an iPhone."),
                iPadOnly: true),
        Feature(edition: 5, symbol: "dock.rectangle", title: String(localized: "Tabs where you want them"),
                text: String(localized: "Keep the tabs at the top, or move them to the bottom within reach of your thumbs, in Settings › Tab Bar."),
                iPadOnly: true),
        // 1.3.0
        Feature(edition: 4, symbol: "arrow.clockwise", title: String(localized: "Pick up where Shrink stopped"),
                text: String(localized: "If iOS stops a shrink, or Offload closes before it ends, the Storage tab lists the videos that weren't shrunk and why, and resumes them with one tap. No original is left behind without a reason.")),
        Feature(edition: 4, symbol: "bell.badge", title: String(localized: "Ready when you are"),
                text: String(localized: "When shrinking finishes on a locked iPhone, Offload tells you the originals are waiting for your approval to delete, instead of showing an error.")),
        Feature(edition: 4, symbol: "rectangle.landscape.rotate", title: String(localized: "Watch sideways"),
                text: String(localized: "Turn the video preview to landscape with one tap. Your video list also updates by itself when Photos changes.")),
        // 1.2.0
        Feature(edition: 3, symbol: "arrow.down.right.and.arrow.up.left", title: String(localized: "Shrink large videos"),
                text: String(localized: "Make smaller copies of big videos right on your iPhone, no cloud account needed. Preview the quality first, and keep the full-quality original in your cloud if you like.")),
        Feature(edition: 3, symbol: "moon.stars", title: String(localized: "Shrink overnight"),
                text: String(localized: "Turn on Overnight Shrink in Settings and Offload shrinks matching videos while your iPhone charges. Free the space with one tap in the morning.")),
        Feature(edition: 3, symbol: "square.on.square", title: String(localized: "Shortcuts and tidy-ups"),
                text: String(localized: "Ask Siri to shrink your large videos, and find originals kept next to their smaller copies on the Storage tab.")),
    ]

    /// What to show someone who last saw `seen`: everything added since for this device, newest first.
    static func features(since seen: Int) -> [Feature] {
        onThisDevice.filter { $0.edition > seen }
    }

    /// The newest edition's features for this device, for the What's New row in Settings.
    static var latest: [Feature] {
        guard let newest = onThisDevice.first?.edition else { return [] }
        return onThisDevice.filter { $0.edition == newest }
    }

    private static var onThisDevice: [Feature] {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        return features.filter { isPad || !$0.iPadOnly }
    }
}

struct WhatsNewView: View {
    /// Kept from when the sheet opened: Continue marks them seen, which would empty the list while it slides away.
    @State private var features: [WhatsNew.Feature]
    let onContinue: () -> Void

    init(features: [WhatsNew.Feature] = WhatsNew.latest, onContinue: @escaping () -> Void) {
        _features = State(initialValue: features)
        self.onContinue = onContinue
    }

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

                    ForEach(features) { feature in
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

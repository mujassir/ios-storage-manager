import SwiftUI
import Photos

struct OnboardingView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PhotoLibraryService.self) private var photos
    @State private var page = 0
    @State private var permissionDenied = false

    private struct Page {
        let symbol: String
        let title: String
        let text: String
    }

    private let pages = [
        Page(symbol: "internaldrive.fill", title: String(localized: "Free up your iPhone"),
             text: String(localized: "See which videos take the most space, then move them to free cloud storage you already have, like Google Drive and OneDrive.")),
        Page(symbol: "lock.shield.fill", title: String(localized: "Your files, your cloud"),
             text: String(localized: "Videos go straight from your iPhone to your own cloud accounts. They never pass through our servers, and we can't see them.")),
        Page(symbol: "play.rectangle.on.rectangle.fill", title: String(localized: "Still yours to watch"),
             text: String(localized: "Browse moved videos in a familiar timeline, stream them anytime, and restore any video back to Photos with its original date.")),
        Page(symbol: "arrow.down.right.and.arrow.up.left", title: String(localized: "No cloud? Shrink instead"),
             text: String(localized: "Make smaller copies of large videos right on your iPhone and keep them in Photos. Date, place and albums stay the same.")),
    ]

    var body: some View {
        VStack(spacing: 24) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    let item = pages[index]
                    VStack(spacing: 20) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 72))
                            .foregroundStyle(.tint)
                            .symbolEffect(.bounce, value: page)
                        Text(item.title).font(.largeTitle.bold()).multilineTextAlignment(.center)
                        Text(item.text).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 32)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            if permissionDenied {
                ErrorBanner(message: String(localized: "Photos access is off. You can turn it on in Settings › Apps › Offload › Photos."))
                    .padding(.horizontal)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }

            Button {
                if page < pages.count - 1 {
                    withAnimation { page += 1 }
                } else {
                    Task { await finish() }
                }
            } label: {
                Text(page < pages.count - 1 ? "Continue" : "Allow Photos Access")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }

    private func finish() async {
        let status = await photos.requestAuthorization()
        if status == .authorized || status == .limited {
            // A new install has nothing to catch up on.
            settings.lastSeenWhatsNewEdition = WhatsNew.edition
            settings.hasCompletedOnboarding = true
        } else {
            permissionDenied = true
        }
    }
}

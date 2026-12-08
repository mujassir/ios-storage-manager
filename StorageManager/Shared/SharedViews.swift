import SwiftUI
import AuthenticationServices

/// Thumbnail of a video still in the Photos library.
struct AssetThumbnail: View {
    @Environment(PhotoLibraryService.self) private var photos
    let identifier: String
    var side: CGFloat = 64

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image {
                Image(uiImage: image).resizable().scaledToFill().allowsHitTesting(false)
            } else {
                Image(systemName: "video").foregroundStyle(.secondary)
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: 10))
        // A filled image spills past the frame for taps even when clipped; keep taps inside the square
        // (otherwise a wide video's thumbnail takes taps meant for the checkbox next to it).
        .contentShape(.rect(cornerRadius: 10))
        .task(id: identifier) {
            image = await photos.thumbnail(for: identifier, size: CGSize(width: side * 3, height: side * 3))
        }
    }
}

/// Thumbnail stored in the catalog (works on a new device before any account is reconnected).
struct CatalogThumbnail: View {
    let data: Data?

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill().allowsHitTesting(false)
            } else {
                Image(systemName: "film").font(.title2).foregroundStyle(.secondary)
            }
        }
    }
}

extension ProviderKind {
    /// Each service's own brand color, so its icon is recognizable at a glance.
    var brandColor: Color {
        switch self {
        case .googleDrive: Color(red: 0.06, green: 0.62, blue: 0.35) // Google green #0F9D58
        case .oneDrive: Color(red: 0.0, green: 0.47, blue: 0.83)     // Microsoft blue #0078D4
        case .dropbox: Color(red: 0.0, green: 0.38, blue: 1.0)       // Dropbox blue #0061FE
        case .pcloud: Color(red: 0.09, green: 0.75, blue: 0.82)      // pCloud teal #17BED0
        }
    }
}

struct ProviderBadge: View {
    let provider: ProviderKind

    var body: some View {
        Image(systemName: provider.symbolName)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(provider.brandColor)
            .padding(5)
            .glassEffect(.regular, in: .circle)
            .accessibilityLabel(provider.displayName)
    }
}

/// Used / total bar for a phone or cloud account.
struct UsageBar: View {
    let used: Int64
    let total: Int64
    var tint: Color = .accentColor

    private var fraction: Double { total > 0 ? min(1, Double(used) / Double(total)) : 0 }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(fraction > 0.9 ? Color.red : tint).frame(width: proxy.size.width * fraction)
            }
        }
        .frame(height: 8)
        .accessibilityElement()
        .accessibilityLabel("\(ByteFormatting.string(used)) of \(ByteFormatting.string(total)) used")
    }
}

struct ErrorBanner: View {
    let message: String
    var systemImage = "exclamationmark.triangle.fill"

    var body: some View {
        Label(message, systemImage: systemImage)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.yellow.opacity(0.15), in: .rect(cornerRadius: 12))
    }
}

extension WebAuthenticationSession {
    /// Adapts SwiftUI's web authentication session to the OAuth client.
    var presenter: WebAuthPresenter {
        { url, scheme, ephemeral in
            try await authenticate(using: url, callbackURLScheme: scheme,
                                   preferredBrowserSession: ephemeral ? .ephemeral : nil)
        }
    }
}

extension Error {
    /// The user closed the sign-in sheet; not worth an alert.
    var isUserCancelledSignIn: Bool {
        (self as? ASWebAuthenticationSessionError)?.code == .canceledLogin
    }
}

extension Date {
    var monthYearTitle: String { formatted(.dateTime.month(.wide).year()) }
}

/// On a full-width iPad, keeps lists and cards to a comfortable width in the middle of the screen
/// instead of stretching rows edge to edge. iPhone and narrow iPad windows are unchanged.
struct ReadableContentWidth: ViewModifier {
    /// Widest the content gets, in points.
    static let maxWidth: CGFloat = 820

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// nil keeps the system's own margins.
    private var margin: CGFloat? {
        guard horizontalSizeClass == .regular else { return nil }
        let side = (width - Self.maxWidth) / 2
        return side > 20 ? side : nil
    }
}

extension View {
    func readableContentWidth() -> some View {
        modifier(ReadableContentWidth())
    }
}

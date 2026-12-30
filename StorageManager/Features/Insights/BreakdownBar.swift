import SwiftUI

extension StorageBreakdown.Kind {
    var color: Color {
        switch self {
        case .videos: .blue
        case .photos: .green
        case .livePhotos: .orange
        case .screenshots: .purple
        case .other: .gray
        }
    }
}

/// The iPhone's storage in one bar: a colored part for each kind, then the free space.
struct BreakdownBar: View {
    let breakdown: StorageBreakdown

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 1.5) {
                ForEach(breakdown.parts) { part in
                    Rectangle()
                        .fill(part.kind.color)
                        .frame(width: max(2, proxy.size.width * fraction(part.bytes)))
                }
                Spacer(minLength: 0)
            }
            .frame(width: proxy.size.width, alignment: .leading)
            .background(.quaternary)
            .clipShape(.capsule)
        }
        .frame(height: 14)
        .accessibilityElement()
        .accessibilityLabel("\(ByteFormatting.string(breakdown.totalBytes - breakdown.freeBytes)) of \(ByteFormatting.string(breakdown.totalBytes)) used")
    }

    private func fraction(_ bytes: Int64) -> Double {
        // A little under 1, so the gaps between parts fit when the iPhone is full.
        breakdown.totalBytes > 0 ? min(1, Double(bytes) / Double(breakdown.totalBytes)) * 0.97 : 0
    }
}

/// What each color means, with its size.
struct BreakdownLegend: View {
    let breakdown: StorageBreakdown

    var body: some View {
        VStack(spacing: 6) {
            ForEach(breakdown.parts) { part in
                HStack(spacing: 8) {
                    Circle().fill(part.kind.color).frame(width: 9, height: 9)
                    Text(part.kind.title)
                    Spacer()
                    Text(ByteFormatting.string(part.bytes)).monospacedDigit().foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.subheadline)
    }
}

import SwiftUI

/// A grid of photos and videos to pick from. Tap to select; touch and hold for a closer look.
struct MediaGrid: View {
    let items: [MediaItem]
    @Binding var selection: Set<String>
    var onPlay: ((MediaItem) -> Void)?

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 3)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 3) {
            ForEach(items) { item in
                MediaCell(item: item, isSelected: selection.contains(item.id)) {
                    if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
                }
                .contextMenu {
                    // A menu without items wouldn't open, and the preview is the point.
                    Button(selection.contains(item.id) ? "Deselect" : "Select",
                           systemImage: selection.contains(item.id) ? "circle" : "checkmark.circle") {
                        if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
                    }
                    if item.isVideo, let onPlay {
                        Button("Play", systemImage: "play") { onPlay(item) }
                    }
                } preview: {
                    MediaPreview(identifier: item.id)
                }
            }
        }
    }
}

private struct MediaCell: View {
    let item: MediaItem
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            SquareThumbnail(identifier: item.id)
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: 3) {
                        if item.isVideo { Image(systemName: "video.fill") }
                        if item.bytes > 0 { Text(ByteFormatting.string(item.bytes)) } else { Image(systemName: "icloud") }
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.5), in: .capsule)
                    .padding(4)
                }
                .overlay(alignment: .topTrailing) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, isSelected ? Color.accentColor : Color.black.opacity(0.25))
                        .font(.title3)
                        .padding(5)
                }
                .overlay {
                    if isSelected { Rectangle().strokeBorder(Color.accentColor, lineWidth: 3) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.date?.formatted(date: .abbreviated, time: .shortened) ?? item.filename)
        .accessibilityValue(ByteFormatting.string(item.bytes))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A square picture that fills the width it's given.
struct SquareThumbnail: View {
    @Environment(PhotoLibraryService.self) private var photos
    let identifier: String
    @State private var image: UIImage?

    var body: some View {
        Rectangle()
            .fill(.quaternary)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().allowsHitTesting(false)
                }
            }
            .clipped()
            .contentShape(.rect)
            .task(id: identifier) {
                image = await photos.thumbnail(for: identifier, size: CGSize(width: 360, height: 360))
            }
    }
}

/// The whole picture, larger, before deciding.
struct MediaPreview: View {
    @Environment(PhotoLibraryService.self) private var photos
    let identifier: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                ProgressView().frame(width: 280, height: 280)
            }
        }
        .task { image = await photos.preview(for: identifier) }
    }
}

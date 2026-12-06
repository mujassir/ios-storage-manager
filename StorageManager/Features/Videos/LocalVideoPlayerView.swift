import SwiftUI
import AVKit

/// Full-screen playback of a video that's still in the Photos library.
struct LocalVideoPlayerView: View {
    let video: VideoAsset

    @Environment(PhotoLibraryService.self) private var photos
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var errorMessage: String?
    @State private var isLandscape = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let player {
                    PlayerView(player: player).ignoresSafeArea(edges: .bottom)
                } else if let errorMessage {
                    ContentUnavailableView("Can't Play Video", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
                        .foregroundStyle(.white)
                } else {
                    ProgressView(video.isLocallyAvailable ? "Loading…" : "Streaming from iCloud…")
                        .tint(.white)
                        .foregroundStyle(.white)
                }
            }
            .navigationTitle(video.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? video.filename)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Label("Back", systemImage: "chevron.left").labelStyle(.titleAndIcon)
                    }
                    .keyboardShortcut(.cancelAction)
                }
                if OrientationLock.isPhone {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            isLandscape.toggle()
                            OrientationLock.rotate(toLandscape: isLandscape)
                        } label: {
                            Label(isLandscape ? "Portrait" : "Landscape",
                                  systemImage: isLandscape ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate")
                        }
                        .accessibilityHint(isLandscape ? "Turns the video upright" : "Turns the video sideways to fill the screen")
                    }
                }
            }
        }
        .task(id: video.id) {
            do {
                let player = AVPlayer(playerItem: try await photos.playerItem(for: video.id))
                self.player = player
                player.play()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        .onDisappear {
            player?.pause()
            // The rest of Offload is portrait.
            if isLandscape { OrientationLock.rotate(toLandscape: false) }
        }
    }
}

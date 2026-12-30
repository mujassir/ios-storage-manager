import SwiftUI

/// How to clear the space other apps use. iOS doesn't let Offload do it, or see how much there is.
struct AppGuide: Identifiable {
    let name: String
    let symbol: String
    let steps: [String]
    let note: String?
    var id: String { name }

    static let all: [AppGuide] = [
        AppGuide(name: String(localized: "See Every App's Size"), symbol: "iphone", steps: [
            String(localized: "Open Settings › General › iPhone Storage and wait for the list."),
            String(localized: "Look for large apps with an old Last Used date."),
            String(localized: "Tap one, then Offload App to keep its data, or Delete App to remove everything."),
        ], note: String(localized: "Turn on Offload Unused Apps to let iOS do this by itself.")),
        AppGuide(name: String(localized: "Messages"), symbol: "message", steps: [
            String(localized: "Open Settings › General › iPhone Storage › Messages."),
            String(localized: "Tap Review Large Attachments, then Edit, and delete what you don't need."),
        ], note: nil),
        AppGuide(name: String(localized: "WhatsApp"), symbol: "phone.bubble", steps: [
            String(localized: "In WhatsApp, open Settings › Storage and Data › Manage Storage."),
            String(localized: "Review items larger than 5 MB and the chats at the top of the list."),
        ], note: String(localized: "Deleting media there also removes it from the chat.")),
        AppGuide(name: String(localized: "Telegram"), symbol: "paperplane", steps: [
            String(localized: "In Telegram, open Settings › Data and Storage › Storage Usage."),
            String(localized: "Tap Clear Cache. Media stays in Telegram's cloud and downloads again when you open it."),
        ], note: nil),
        AppGuide(name: String(localized: "Podcasts and Music"), symbol: "headphones", steps: [
            String(localized: "Open Settings › General › iPhone Storage and tap Podcasts or Music."),
            String(localized: "Swipe left on downloads you've finished with."),
        ], note: nil),
        AppGuide(name: String(localized: "Offline Maps"), symbol: "map", steps: [
            String(localized: "In Apple Maps or Google Maps, tap your picture, then Offline Maps."),
            String(localized: "Delete the areas you no longer need."),
        ], note: nil),
        AppGuide(name: String(localized: "Safari"), symbol: "safari", steps: [
            String(localized: "Open Settings › Apps › Safari."),
            String(localized: "Tap Clear History and Website Data."),
        ], note: String(localized: "This signs you out of websites.")),
        AppGuide(name: String(localized: "Streaming Apps"), symbol: "play.tv", steps: [
            String(localized: "Open the app's downloads list and remove what you've watched or no longer listen to."),
            String(localized: "Look in the app's own settings for a Clear Cache or Storage option."),
        ], note: nil),
    ]
}

struct GuidesView: View {
    var body: some View {
        List {
            Section {
                ForEach(AppGuide.all) { guide in
                    DisclosureGroup {
                        ForEach(Array(guide.steps.enumerated()), id: \.offset) { index, step in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text((index + 1).formatted()).bold().foregroundStyle(.tint)
                                Text(step)
                            }
                        }
                        if let note = guide.note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                    } label: {
                        Label(guide.name, systemImage: guide.symbol)
                    }
                }
            } footer: {
                Text("iOS doesn't let Offload clear other apps, so these are steps for you to follow. Menus can differ between app versions.")
            }
        }
        .readableContentWidth()
        .navigationTitle("Clear Other Apps")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// What the camera's settings cost, and where to change them.
struct CameraTipView: View {
    let usage: CameraUsage

    var body: some View {
        List {
            Section {
                LabeledContent("New videos each month", value: ByteFormatting.string(usage.bytesPerMonth))
                LabeledContent("Above 1080p", value: ByteFormatting.string(usage.highResBytesPerMonth))
                LabeledContent("The same in 1080p", value: ByteFormatting.string(usage.highResIn1080pPerMonth))
            } footer: {
                Text("From videos in your library dated in the last 90 days. The 1080p size uses Apple's figure of about 60 MB a minute.")
            }
            Section("Record smaller videos") {
                Text("Open Settings › Camera › Record Video and choose 1080p HD at 30 fps. Switch back to 4K for the moments that matter.")
                Text("In Settings › Camera › Formats, choose High Efficiency.")
            }
        }
        .readableContentWidth()
        .navigationTitle("Camera Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}

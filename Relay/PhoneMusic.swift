import SwiftUI

/// What plays on the phone.
struct PhoneMedia: Equatable {
    let title: String
    var artist, app: String?
    let isPlaying: Bool
    var art: Data?
}

/// The phone's music, for both the window and the menu. The phone only looks while one of them is open.
struct PhoneMusicRow: View {
    let companion: Companion

    var body: some View {
        Group {
            if let media = companion.phoneMedia {
                GroupBox {
                    HStack(spacing: 10) {
                        picture(of: media).frame(width: 36, height: 36)
                            .clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(media.title).fontWeight(.medium).lineLimit(1).help(media.title)
                            Text(media.artist ?? "On your phone").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                        Spacer(minLength: 4)
                        button("Previous", "backward.fill", "previous")
                        button(media.isPlaying ? "Pause" : "Play", media.isPlaying ? "pause.fill" : "play.fill", "playPause")
                        button("Next", "forward.fill", "next")
                    }
                    .padding(4)
                }
            } else {
                // Something has to be here to notice when this is opened and closed.
                Color.clear.frame(height: 0)
            }
        }
        .onAppear { companion.mediaViewers += 1 }
        .onDisappear { companion.mediaViewers -= 1 }
    }

    @ViewBuilder private func picture(of media: PhoneMedia) -> some View {
        if let image = media.art.flatMap(NSImage.init(data:)) {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else if let app = media.app, let icon = AppStyle.image(for: app) {
            Image(nsImage: icon).resizable()
        } else {
            Image(systemName: "music.note").foregroundStyle(.secondary)
        }
    }

    private func button(_ title: String, _ symbol: String, _ action: String) -> some View {
        Button { companion.controlPhoneMedia(action) } label: {
            Image(systemName: symbol).frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel("\(title) on your phone")
    }
}

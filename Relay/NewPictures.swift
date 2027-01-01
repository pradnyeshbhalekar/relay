import Observation
import SwiftUI

/// A screenshot or photo that was just taken on the phone.
struct NewPicture: Identifiable {
    let id = UUID().uuidString
    let path, name: String
    let isScreenshot: Bool
    let preview: NSImage
    /// Set once the whole picture is here.
    var file: URL?
    var hasFailed = false
}

/// Shows new screenshots in the corner of the screen for a moment, ready to drag, copy or save.
@MainActor @Observable
final class NewPictures {
    var showsScreenshots: Bool { didSet { save() } }
    var showsPhotos: Bool { didSet { save() } }
    private(set) var shown: [NewPicture] = []

    @ObservationIgnored private let companion: Companion
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var hiding: [String: Task<Void, Never>] = [:]
    @ObservationIgnored var showsPanel = true
    @ObservationIgnored var stays = 12.0

    init(companion: Companion, defaults: UserDefaults = .standard) {
        self.companion = companion
        self.defaults = defaults
        showsScreenshots = defaults.object(forKey: "showsScreenshots") as? Bool ?? true
        showsPhotos = defaults.bool(forKey: "showsPhotos")
        // Left over if Relay was quit while one was shown.
        try? FileManager.default.removeItem(at: companion.quietFolder)
        companion.onNewPicture = { [weak self] in self?.take($0) }
        companion.pictureWishes = .init(screenshots: showsScreenshots, photos: showsPhotos)
    }

    private func save() {
        defaults.set(showsScreenshots, forKey: "showsScreenshots")
        defaults.set(showsPhotos, forKey: "showsPhotos")
        companion.pictureWishes = .init(screenshots: showsScreenshots, photos: showsPhotos)
    }

    private func take(_ picture: NewPicture) {
        guard picture.isScreenshot ? showsScreenshots : showsPhotos else { return }
        if shown.count >= 3 { hide(shown[0]) }
        shown.append(picture)
        update()
        hideLater(picture)
        Task {
            do {
                try await companion.fetchFile(picture.path, as: picture.id) { [weak self] in self?.fetched(picture.id, file: $0) }
            } catch { fetched(picture.id, file: nil) }
        }
    }

    private func fetched(_ id: String, file: URL?) {
        guard let index = shown.firstIndex(where: { $0.id == id }) else {
            if let file { companion.discardQuiet(file) }
            return
        }
        shown[index].file = file
        shown[index].hasFailed = file == nil
    }

    func hover(_ picture: NewPicture, isOver: Bool) {
        if isOver { hiding.removeValue(forKey: picture.id)?.cancel() } else { hideLater(picture) }
    }

    private func hideLater(_ picture: NewPicture) {
        hiding[picture.id]?.cancel()
        hiding[picture.id] = Task {
            try? await Task.sleep(for: .seconds(stays))
            if !Task.isCancelled { hide(picture) }
        }
    }

    func hide(_ picture: NewPicture) {
        hiding.removeValue(forKey: picture.id)?.cancel()
        guard let index = shown.firstIndex(where: { $0.id == picture.id }) else { return }
        let file = shown.remove(at: index).file
        update()
        guard let file else { return companion.cancelFetch(picture.id) }
        Task {
            // An app it was dropped on may still be reading it.
            try? await Task.sleep(for: .seconds(60))
            companion.discardQuiet(file)
        }
    }

    func copy(_ picture: NewPicture) {
        guard let file = picture.file, let image = NSImage(contentsOf: file) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
        hide(picture)
    }

    func save(_ picture: NewPicture) {
        guard let file = picture.file else { return }
        Task {
            let copy = URL.temporaryDirectory.appending(path: "Relay-\(UUID().uuidString)")
            guard (try? FileManager.default.copyItem(at: file, to: copy)) != nil,
                let saved = try? await IncomingFile.save(copy, as: picture.name, in: companion.downloads) else { return }
            NSWorkspace.shared.activateFileViewerSelecting([saved])
            hide(picture)
        }
    }

    private func update() {
        guard showsPanel else { return }
        guard !shown.isEmpty else {
            panel?.close()
            panel = nil
            return
        }
        let panel = panel ?? makePanel()
        self.panel = panel
        guard let content = panel.contentView, let area = NSScreen.main?.visibleFrame else { return }
        // The view changes on the next pass.
        Task {
            content.layoutSubtreeIfNeeded()
            let size = content.fittingSize
            panel.setFrame(NSRect(x: area.maxX - size.width - 16, y: area.minY + 16, width: size.width, height: size.height), display: true)
            panel.orderFrontRegardless()
        }
    }

    private func makePanel() -> NSPanel {
        // Non-activating, so it doesn't take the keyboard away from what you're typing in.
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = FirstClickView(rootView: NewPicturesView(pictures: self))
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        return panel
    }
}

private final class FirstClickView: NSHostingView<NewPicturesView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct NewPicturesView: View {
    let pictures: NewPictures

    var body: some View {
        VStack(spacing: 10) {
            ForEach(pictures.shown) { NewPictureCard(picture: $0, pictures: pictures) }
        }
        .fixedSize()
    }
}

private struct NewPictureCard: View {
    let picture: NewPicture
    let pictures: NewPictures

    var body: some View {
        VStack(spacing: 8) {
            image
            HStack(spacing: 6) {
                Button("Copy") { pictures.copy(picture) }
                Button("Save") { pictures.save(picture) }.help("Saves it in Downloads")
                Spacer(minLength: 0)
                if picture.file == nil && !picture.hasFailed { ProgressView().controlSize(.small) }
            }
            .disabled(picture.file == nil)
            .controlSize(.small)
            if picture.hasFailed {
                Text("It didn't arrive.").font(.caption).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .frame(width: 190)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.1)) }
        .overlay(alignment: .topTrailing) {
            Button { pictures.hide(picture) } label: {
                Image(systemName: "xmark.circle.fill").font(.title3).symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.55))
            }
            .buttonStyle(.plain).padding(14).help("Dismiss").accessibilityLabel("Dismiss")
        }
        .onHover { pictures.hover(picture, isOver: $0) }
    }

    @ViewBuilder private var image: some View {
        let image = Image(nsImage: picture.preview).resizable().aspectRatio(contentMode: .fit)
            .frame(maxWidth: 170, maxHeight: 170).clipShape(RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel(picture.isScreenshot ? "New screenshot from your phone" : "New photo from your phone")
        if let file = picture.file {
            image.onDrag { NSItemProvider(contentsOf: file) ?? NSItemProvider() }.help("Drag it into any app")
        } else {
            image
        }
    }
}

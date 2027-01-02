import AppKit

/// Sending things to the phone, for both the window and the menu.
@MainActor
enum Sending {
    /// Text and photos go on the phone's clipboard. Photos and files also go to its Downloads.
    static func clipboard(with monitor: PhoneMonitor, to companion: Companion) {
        switch Copied.read() {
        case .files(let copied): files(copied, to: companion)
        case .text(let text):
            // Password managers mark what they copy this way.
            let isSecret = NSPasteboard.general.types?.contains(.init("org.nspasteboard.ConcealedType")) == true
            monitor.copyToPhone(text, isSecret: isSecret)
        case nil: monitor.copyToPhone("", isSecret: false)
        }
    }

    static func copiedLink(with monitor: PhoneMonitor) {
        monitor.sendLink(NSPasteboard.general.string(forType: .string) ?? "")
    }

    private static var openPanel: NSOpenPanel?

    static func chooseFiles(for companion: Companion) {
        // A second one would let you choose files that then can't be sent, because the first are on their way.
        if let openPanel { return openPanel.makeKeyAndOrderFront(nil) }
        let panel = NSOpenPanel()
        openPanel = panel
        panel.allowsMultipleSelection = true
        panel.prompt = "Send"
        panel.message = "Choose files to send to your phone"
        // It would otherwise open behind other apps when it's started from the menu bar.
        NSApp.activate()
        panel.begin {
            openPanel = nil
            if $0 == .OK { files(panel.urls, to: companion) }
        }
    }

    static func files(_ files: [URL], to companion: Companion) {
        guard companion.info?.isMetered != true || mayUseMobileData(for: files) else { return }
        companion.sendFiles(files)
    }

    private static func mayUseMobileData(for files: [URL]) -> Bool {
        let size = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        guard size > 20_000_000 else { return true }
        let alert = NSAlert()
        alert.messageText = "Send \(size.formatted(.byteCount(style: .file))) over mobile data?"
        alert.informativeText = "The phone isn't on Wi-Fi."
        alert.addButton(withTitle: "Send")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }
}

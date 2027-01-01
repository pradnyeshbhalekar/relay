import AppKit

/// Keeps Relay in the menu bar when you quit it with Cmd+Q or from the Dock, so calls and codes still come in.
@MainActor
enum MenuBarStay {
    static let savedKey = "staysInMenuBar"
    static var isOn: Bool { UserDefaults.standard.object(forKey: savedKey) as? Bool ?? true }

    private static var isQuitting = false

    /// Really quits.
    static func quit() {
        isQuitting = true
        NSApp.terminate(nil)
    }

    static func shouldQuit() -> Bool {
        guard isOn, !isQuitting else { return true }
        // Logging out, shutting down and a newer copy of Relay all ask with an event, and have to be obeyed.
        // The Dock does too, but there it's you.
        if let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEQuitApplication {
            let sender = event.attributeDescriptor(forKeyword: keySenderPIDAttr)?.int32Value
            let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
            guard let sender, sender == dock?.processIdentifier,
                event.attributeDescriptor(forKeyword: kAEQuitReason) == nil else { return true }
        }
        for window in NSApp.windows where window.isVisible && window.styleMask.contains(.closable) && !(window is NSPanel) {
            window.close()
        }
        return false
    }

    /// The Dock icon is only there together with the window.
    static func windowOpened() { NSApp.setActivationPolicy(.regular) }
    static func windowClosed() { if isOn { NSApp.setActivationPolicy(.accessory) } }
}

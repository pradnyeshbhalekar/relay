import SwiftUI
import UserNotifications

@main
struct RelayApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Relay", id: "main") {
            MainWindow(monitor: delegate.monitor, notifications: delegate.notifications, texts: delegate.texts,
                clipboard: delegate.clipboard, codes: delegate.codes, files: delegate.files,
                pictures: delegate.pictures, copies: delegate.copies, touchpad: delegate.touchpad,
                showCall: { delegate.callWindow.show() },
                showPairing: { delegate.pairingWindow.show() })
                .onAppear { MenuBarStay.windowOpened() }
                .onDisappear { MenuBarStay.windowClosed() }
        }
        .defaultSize(width: 900, height: 620)
        .commands {
            CommandGroup(replacing: .appSettings) { PageButton(page: .settings, title: "Settings…", key: ",") }
            CommandGroup(replacing: .appTermination) { QuitButtons() }
            // There are no help pages.
            CommandGroup(replacing: .help) {}
            SidebarCommands()
            // There's no File menu to close windows from, because there's nothing new to make.
            CommandGroup(before: .windowSize) {
                Button("Close") { NSApp.keyWindow?.performClose(nil) }.keyboardShortcut("w")
            }
            CommandGroup(before: .sidebar) {
                ForEach(Array(MainWindow.Page.allCases.enumerated()), id: \.element) { index, page in
                    PageButton(page: page, title: page.rawValue, key: KeyEquivalent(Character("\(index + 1)")))
                }
                Divider()
            }
            CommandMenu("Phone") {
                PhoneMenu(monitor: delegate.monitor, companion: delegate.companion, texts: delegate.texts,
                    showCall: { delegate.callWindow.show() },
                    showPairing: { delegate.pairingWindow.show() })
            }
        }

        MenuBarExtra {
            MenuBarMenu(delegate: delegate)
        } label: {
            MenuBarIcon(monitor: delegate.monitor, isFirst: delegate.isFirstIcon)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarMenu: View {
    let delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        MenuView(monitor: delegate.monitor, companion: delegate.companion, codes: delegate.codes,
            showCall: { delegate.callWindow.show() },
            showPairing: { delegate.pairingWindow.show() },
            showWindow: {
                openWindow(id: "main")
                NSApp.activate()
            })
    }
}

/// Opens a page, and the window if it was closed.
private struct PageButton: View {
    let page: MainWindow.Page
    let title: String
    let key: KeyEquivalent
    @AppStorage(MainWindow.Page.savedKey) private var current = MainWindow.Page.home
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(title) {
            current = page
            openWindow(id: "main")
        }
        .keyboardShortcut(key)
    }
}

/// Says what Cmd+Q really does.
private struct QuitButtons: View {
    @AppStorage(MenuBarStay.savedKey) private var stays = true

    var body: some View {
        Button(stays ? "Close to Menu Bar" : "Quit Relay") { NSApp.terminate(nil) }.keyboardShortcut("q")
        if stays {
            Button("Quit Relay Completely") { MenuBarStay.quit() }.keyboardShortcut("q", modifiers: [.command, .option])
        }
    }
}

private struct PhoneMenu: View {
    let monitor: PhoneMonitor
    let companion: Companion
    let texts: TextMonitor
    let showCall: () -> Void
    let showPairing: () -> Void

    var body: some View {
        let info = companion.info
        Button("Send Files…") { Sending.chooseFiles(for: companion) }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(!companion.canSendFiles)
        Button("Copy to Phone") { Sending.clipboard(with: monitor, to: companion) }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(info?.canShare != true)
        Button("Send Link") { Sending.copiedLink(with: monitor) }
            .keyboardShortcut("l", modifiers: [.command, .shift])
            .disabled(info == nil)
        Button(info?.isRinging == true ? "Stop Ringing" : "Ring Phone") { monitor.setRinging(info?.isRinging != true) }
            .disabled(info == nil)
        Divider()
        Button("Show Call", action: showCall).disabled(!monitor.hasCall)
        Button("Reload Texts and Contacts") {
            texts.reload()
            monitor.loadContacts()
        }
        .keyboardShortcut("r")
        .disabled(companion.state != .connected)
        if companion.state != .connected {
            Divider()
            Button(companion.state == .notPaired ? "Pair Phone…" : "Pair Again…", action: showPairing)
        }
    }
}

private struct MenuBarIcon: View {
    let monitor: PhoneMonitor
    let isFirst: () -> Bool
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        image.accessibilityLabel("Relay")
            // Otherwise macOS only opens the window the first time Relay ever starts.
            .onAppear { if isFirst() { openWindow(id: "main") } }
    }

    private var image: Image {
        if !monitor.isConnected { return Image(nsImage: Self.dimmed) }
        switch monitor.callState {
        case .ringing: return Image(systemName: "phone.arrow.down.left.fill")
        case .calling, .onCall: return Image(systemName: "phone.connection.fill")
        case .idle, .unknown: return Image("MenuBarIcon")
        }
    }

    /// A picture of its own, because the menu bar ignores SwiftUI's opacity.
    private static let dimmed: NSImage = {
        let icon = NSImage(resource: .menuBarIcon)
        let image = NSImage(size: icon.size, flipped: false) {
            icon.draw(in: $0, from: .zero, operation: .sourceOver, fraction: 0.4)
            return true
        }
        image.isTemplate = true
        return image
    }()
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let companion = Companion()
    private(set) lazy var monitor = PhoneMonitor(companion: companion)
    private(set) lazy var notifications = NotificationMonitor(companion: companion)
    private(set) lazy var texts = TextMonitor(companion: companion)
    private(set) lazy var codes = LoginCodes(texts: texts)
    private(set) lazy var clipboard = ClipboardSync(companion: companion)
    private(set) lazy var pairingWindow = PairingWindow(companion: companion)
    private var batteryWarning = BatteryWarning()
    private(set) lazy var callWindow = CallWindow(monitor: monitor)
    private(set) lazy var ringer = MacRinger(companion: companion, monitor: monitor)
    private(set) lazy var files = PhoneFiles(companion: companion)
    private(set) lazy var pictures = NewPictures(companion: companion)
    private(set) lazy var copies = PhoneCopies(companion: companion, clipboard: clipboard)
    private(set) lazy var touchpad = Touchpad(companion: companion)
    private(set) lazy var controls = MacControls(companion: companion)
    private(set) lazy var playing = PlayingWatch(companion: companion)
    private(set) lazy var cable = CableSetup(companion: companion, monitor: monitor, copies: copies, codes: codes)
    private let ringWindow = RingWindow()
    private var hasIcon = false

    /// True once, when Relay starts.
    func isFirstIcon() -> Bool {
        defer { hasIcon = true }
        return !hasIcon
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        closeOtherCopies()
        monitor.onCallChanged = { [weak self] in
            // First, so that it's quiet before the ringtone starts.
            self?.ringer.callChanged()
            self?.callWindow.callChanged(from: $0, to: $1)
        }
        ringer.onChange = { [ringer, ringWindow] in ringWindow.ringingChanged($0) { ringer.stop() } }
        companion.macDetails = MacDetails.current
        _ = controls
        _ = playing
        _ = pictures
        _ = copies
        _ = touchpad
        cable.onNotice = { NotificationMonitor.showCable($0) }
        cable.onReady = { NotificationMonitor.clearCable() }
        cable.start()
        companion.onLink = { NSWorkspace.shared.open($0) }
        companion.onClipboard = { [clipboard] in clipboard.take($0) }
        companion.onFile = { NotificationMonitor.showFile($0) }
        companion.onFileProblem = { NotificationMonitor.showFileProblem($0, $1) }
        companion.onInfo = { [weak self] in
            if self?.batteryWarning.isNeeded(for: $0) == true, let level = $0.battery {
                NotificationMonitor.showLowBattery(level)
            }
        }
        codes.onTextCode = { [monitor] in
            NotificationMonitor.showCode($0, from: PhoneNumber.contactName(for: $0.source, in: monitor.contacts) ?? $0.source)
        }
        notifications.onNew = { [codes, notifications] item in
            // It still counts as seen, so it doesn't show up later when that app is closed.
            let isOnMac = MacApps.isOn && MacApps.isOpen(item.app)
            guard item.isHidden else {
                // Codes are still kept for the menu.
                if codes.takeNotification(item), !isOnMac { NotificationMonitor.showOnMac(item) }
                return
            }
            if isOnMac { return }
            Task {
                // It may also have been cleared on the phone while waiting.
                if await !codes.cameAsText(item), notifications.current.contains(where: { $0.key == item.key }) {
                    NotificationMonitor.showHidden(item)
                }
            }
        }
        codes.start()
        monitor.onMissedCall = { NotificationMonitor.showMissedCall(from: $0) }
        monitor.onCallOver = { NotificationMonitor.showCallOver($0, with: $1) }
        monitor.start()

        UNUserNotificationCenter.current().delegate = self
        NotificationMonitor.addButtons()
        Task { await notifications.askPermission() }
        companion.start()
        clipboard.start()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [companion] _ in MainActor.assumeIsolated { companion.checkConnection() } }
    }

    /// Closing the window leaves Relay in the menu bar, so calls still ring here.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MenuBarStay.shouldQuit() ? .terminateNow : .terminateCancel
    }

    /// The phone accepts one connection, so two copies of Relay would keep cutting each other off.
    private func closeOtherCopies() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) where app != .current {
            app.terminate()
        }
    }

    // Runs when you click a notification or one of its buttons.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let content = response.notification.request.content
        let isCopyClick = response.actionIdentifier == UNNotificationDefaultActionIdentifier
            && content.userInfo["copiesOnClick"] as? Bool == true
        if isCopyClick || response.actionIdentifier == NotificationMonitor.copyAction {
            if let code = content.userInfo["code"] as? String { await NotificationMonitor.copy(code) }
            return
        }
        if let file = content.userInfo["file"] as? String {
            // Shows it in Finder rather than opening it.
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
                NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: file)])
            }
            return
        }
        guard let text = (response as? UNTextInputNotificationResponse)?.userText, !text.isEmpty,
            let key = content.userInfo["key"] as? String,
            let conversation = content.userInfo["conversation"] as? String
        else { return }
        await notifications.reply(
            text, key: key, conversation: conversation, app: content.title, person: content.subtitle)
    }

    // Shows banners even while Relay's own menu is open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

import SwiftUI

/// Relay's window: a sidebar, and one page at a time.
struct MainWindow: View {
    enum Page: String, CaseIterable, Identifiable {
        case home = "Home", messages = "Messages", calls = "Calls", files = "Files", notifications = "Notifications", settings = "Settings"
        /// Where the open page is saved. The menus change it there too.
        static let savedKey = "page"
        var id: Self { self }
        var symbol: String {
            switch self {
            case .home: "house.fill"
            case .messages: "message.fill"
            case .calls: "phone.fill"
            case .files: "folder.fill"
            case .notifications: "bell.fill"
            case .settings: "gearshape.fill"
            }
        }
    }

    let monitor: PhoneMonitor
    let notifications: NotificationMonitor
    let texts: TextMonitor
    let clipboard: ClipboardSync
    let codes: LoginCodes
    let files: PhoneFiles
    let pictures: NewPictures
    let copies: PhoneCopies
    let touchpad: Touchpad
    let showCall: () -> Void
    let showPairing: () -> Void
    @AppStorage(Page.savedKey) private var page = Page.home
    @AppStorage(FrostedGlass.savedKey) private var isBlurred = false
    /// Kept here so it survives a look at another page.
    @State private var number = ""

    private var companion: Companion { notifications.companion }

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: Binding(get: { page }, set: { page = $0 ?? page })) { page in
                Label(page.rawValue, systemImage: page.symbol).tag(page)
                    .badge(page == .notifications ? notifications.current.count : 0)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 190, max: 240)
            .safeAreaInset(edge: .bottom) { ConnectionBadge(companion: companion).padding(14) }
        } detail: {
            detail
                // The zero stops tall pages from growing past the window and pushing the sidebar out of it.
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                // Lists and forms would otherwise cover the glass.
                .scrollContentBackground(isBlurred ? .hidden : .automatic)
                .background { if isBlurred { FrostedGlass().ignoresSafeArea() } }
                .navigationTitle(page.rawValue)
        }
        .frame(minWidth: 780, minHeight: 540)
        .task { await notifications.updatePermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // You may be coming back from System Settings.
            Task { await notifications.updatePermission() }
        }
    }

    @ViewBuilder private var detail: some View {
        switch page {
        case .home:
            HomePage(monitor: monitor, companion: companion, codes: codes, showCall: showCall, showPairing: showPairing)
        case .messages:
            MessagesView(texts: texts, monitor: monitor)
        case .calls:
            CallsPage(monitor: monitor, companion: companion, number: $number, showCall: showCall) {
                texts.target = .init(numbers: [$0])
                texts.wantsTyping = true
                page = .messages
            }
        case .files:
            FilesPage(companion: companion, files: files)
        case .notifications:
            NotificationsPage(notifications: notifications)
        case .settings:
            SettingsPage(monitor: monitor, notifications: notifications, clipboard: clipboard, codes: codes, pictures: pictures, copies: copies, touchpad: touchpad, showPairing: showPairing)
        }
    }
}

/// A small dot and a word, at the bottom of the sidebar.
private struct ConnectionBadge: View {
    let companion: Companion

    var body: some View {
        HStack(spacing: 8) {
            StatusDot(companion: companion)
            Text(companion.statusText).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

struct StatusDot: View {
    let companion: Companion

    var body: some View {
        Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
    }

    private var color: Color {
        switch companion.state {
        case .connected: .green
        case .searching: .orange
        case .notPaired: .gray
        }
    }
}

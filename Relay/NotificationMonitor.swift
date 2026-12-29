import AppKit
import Observation
import UserNotifications

/// Checks the chosen apps for new notifications and shows them on the Mac.
@MainActor @Observable
final class NotificationMonitor {
    /// The only thing saved: which apps are turned on.
    private(set) var chosenApps: Set<String>
    private(set) var knownApps: Set<String> = []
    private(set) var isAllowed = true

    @ObservationIgnored var onNew: @MainActor (PhoneNotification) -> Void = NotificationMonitor.showOnMac
    @ObservationIgnored let companion: Companion
    @ObservationIgnored private let adb = ADBClient()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var polling: Task<Void, Never>?
    /// What was already seen for each app. An app that isn't here hasn't been checked yet.
    @ObservationIgnored private var seen: [String: Set<String>] = [:]

    private static let savedKey = "notificationApps"
    private static let hiddenApps: Set = [
        "android", "com.android.systemui", "com.google.android.dialer",
    ]

    init(companion: Companion, defaults: UserDefaults = .standard) {
        self.companion = companion
        self.defaults = defaults
        chosenApps = Set(defaults.stringArray(forKey: Self.savedKey) ?? AppStyle.startingApps)
        companion.chosenApps = chosenApps
        companion.onSnapshot = { [weak self] in self?.take($0) }
        companion.onApp = { AppStyle.learn($0, name: $1, icon: $2) }
    }

    /// Apps to list in the menu, by name.
    var listedApps: [String] {
        knownApps.union(chosenApps).union(AppStyle.startingApps).subtracting(Self.hiddenApps)
            .sorted { AppStyle.name(of: $0).localizedStandardCompare(AppStyle.name(of: $1)) == .orderedAscending }
    }

    func setApp(_ app: String, isOn: Bool) {
        if isOn { chosenApps.insert(app) } else { chosenApps.remove(app) }
        // Starts fresh, so turning an app on doesn't show its old notifications.
        seen[app] = nil
        defaults.set(chosenApps.sorted(), forKey: Self.savedKey)
        companion.chosenApps = chosenApps
    }

    func start(every interval: Duration = .seconds(5)) {
        guard polling == nil else { return }
        polling = Task {
            while !Task.isCancelled {
                await check()
                try? await Task.sleep(for: interval)
            }
        }
    }

    func askPermission() async {
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        await updatePermission()
    }

    func updatePermission() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        isAllowed = status != .denied
    }

    private func check() async {
        // The companion app sends changes by itself, so adb is only the backup.
        guard companion.state != .connected else { return }
        let asked = chosenApps
        // While the phone is disconnected there's nothing to do; the menu already says so.
        guard let snapshot = try? await adb.notifications(from: asked), companion.state != .connected
        else { return }
        take(snapshot, for: asked)
    }

    private func take(_ snapshot: NotificationSnapshot, for asked: Set<String>? = nil) {
        if snapshot.apps != knownApps { knownApps.formUnion(snapshot.apps) }

        for app in asked ?? chosenApps where chosenApps.contains(app) {
            let current = snapshot.notifications.filter { $0.app == app && $0.isWorthShowing }
            let before = seen[app]
            // Apps often repost old notifications, so the content decides what's new.
            seen[app] = Set(current.map(Self.signature))
            guard let before else { continue }
            for item in current where !before.contains(Self.signature(item)) { onNew(item) }
        }
    }

    private static func signature(_ item: PhoneNotification) -> String {
        // adb lists two times as "a/b". Without the key, both sources give the same result.
        [String(item.when.prefix { $0 != "/" }), item.title, item.text].joined(separator: "\u{0}")
    }

    // MARK: Replies

    static let replyCategory = "reply"

    static func addReplyButton() {
        let reply = UNTextInputNotificationAction(
            identifier: "reply", title: "Reply", options: [],
            textInputButtonTitle: "Send", textInputPlaceholder: "Message")
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: replyCategory, actions: [reply], intentIdentifiers: [])
        ])
    }

    func reply(_ text: String, key: String, conversation: String, app: String, person: String) async {
        guard let problem = await companion.reply(text, key: key, conversation: conversation) else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(app) reply not sent"
        content.subtitle = person
        // Includes the text so it isn't lost.
        content.body = "\(problem)\nYour reply: \(text)"
        content.sound = .default
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    private static func showOnMac(_ item: PhoneNotification) {
        let content = UNMutableNotificationContent()
        content.title = AppStyle.name(of: item.app)
        content.subtitle = item.title
        content.body = item.text
        content.sound = .default
        content.threadIdentifier = item.app
        if item.canReply {
            content.categoryIdentifier = replyCategory
            content.userInfo = ["key": item.key, "conversation": item.conversation]
        }
        if let icon = AppStyle.iconFile(for: item.app),
            let attachment = try? UNNotificationAttachment(identifier: item.app, url: icon) {
            content.attachments = [attachment]
        }
        Task {
            try? await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }
}

/// App names and icons. The companion app sends the real ones; with only adb, these are stand-ins.
@MainActor
enum AppStyle {
    static let startingApps = [
        "com.instagram.android", "com.whatsapp", "com.google.android.apps.messaging",
    ]

    private static let known: [String: (name: String, symbol: String, color: NSColor)] = [
        "com.instagram.android": ("Instagram", "camera.fill", .systemPink),
        "com.whatsapp": ("WhatsApp", "phone.bubble.fill", .systemGreen),
        "com.google.android.apps.messaging": ("Messages", "message.fill", .systemBlue),
        "com.google.android.gm": ("Gmail", "envelope.fill", .systemRed),
        "com.google.android.youtube": ("YouTube", "play.rectangle.fill", .systemRed),
        "com.google.android.googlequicksearchbox": ("Google", "magnifyingglass", .systemBlue),
        "com.ubercab": ("Uber", "car.fill", .black),
    ]

    private static var learned: [String: (name: String, icon: Data?)] = [:]

    static func learn(_ app: String, name: String, icon: Data?) {
        learned[app] = (name, icon)
    }

    static func name(of app: String) -> String {
        if let name = learned[app]?.name { return name }
        if let name = known[app]?.name { return name }
        // com.application.zomato becomes Zomato.
        let generic: Set = ["com", "org", "net", "in", "co", "android", "app", "apps", "mobile", "mobileapp", "google", "application"]
        let parts = app.split(separator: ".").map(String.init)
        return (parts.first { !generic.contains($0) } ?? app).capitalized
    }

    static func image(for app: String) -> NSImage? {
        (learned[app]?.icon ?? drawIcon(for: app)).flatMap(NSImage.init(data:))
    }

    /// Saves the icon as a file, which macOS takes over when the notification is shown.
    static func iconFile(for app: String) -> URL? {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        guard let png = learned[app]?.icon ?? drawIcon(for: app) else { return nil }
        return (try? png.write(to: file)) == nil ? nil : file
    }

    private static func drawIcon(for app: String) -> Data? {
        let style = known[app]
        let size = NSSize(width: 128, height: 128)
        let configuration = NSImage.SymbolConfiguration(pointSize: 64, weight: .semibold)
            .applying(.init(hierarchicalColor: .white))
        let symbol = NSImage(systemSymbolName: style?.symbol ?? "bell.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        let image = NSImage(size: size, flipped: false) { bounds in
            (style?.color ?? .systemGray).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 28, yRadius: 28).fill()
            if let symbol {
                symbol.draw(in: NSRect(
                    x: bounds.midX - symbol.size.width / 2, y: bounds.midY - symbol.size.height / 2,
                    width: symbol.size.width, height: symbol.size.height))
            }
            return true
        }
        return image.tiffRepresentation
            .flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])
    }
}

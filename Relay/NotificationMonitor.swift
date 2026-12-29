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
    /// Called when a notification has gone from the phone, with the ones that are still there.
    @ObservationIgnored var onCleared: @MainActor (_ remaining: Set<String>, _ apps: Set<String>) -> Void =
        NotificationMonitor.clearOnMac
    @ObservationIgnored let companion: Companion
    @ObservationIgnored private let adb = ADBClient()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var polling: Task<Void, Never>?
    /// What was already seen for each app. An app that isn't here hasn't been checked yet.
    @ObservationIgnored private var seen: [String: Set<String>] = [:]

    /// Each app's notifications on the phone at the last check, by key.
    @ObservationIgnored private var keys: [String: Set<String>] = [:]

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
        let apps = (asked ?? chosenApps).intersection(chosenApps)
        // Android briefly reports nothing at all while it restarts the companion app's access.
        // Believing that would clear everything here, then show it all again as new.
        if snapshot.apps.isEmpty && apps.contains(where: { seen[$0] != nil }) { return }
        clearGone(from: snapshot, apps: apps)

        for app in apps {
            let current = snapshot.notifications.filter { $0.app == app && $0.isWorthShowing }
            let before = seen[app]
            // Apps often repost old notifications, so the content decides what's new.
            seen[app] = Set(current.map(Self.signature))
            guard let before else { continue }
            for item in current where !before.contains(Self.signature(item)) { onNew(item) }
        }
    }

    private func clearGone(from snapshot: NotificationSnapshot, apps: Set<String>) {
        var changed: Set<String> = []
        for app in apps {
            let current = Set(snapshot.notifications.filter { $0.app == app }.map(\.key))
            // The first check also covers any left on the Mac since Relay last ran.
            if keys[app].map({ !$0.isSubset(of: current) }) ?? true { changed.insert(app) }
            keys[app] = current
        }
        if !changed.isEmpty { onCleared(Set(snapshot.notifications.map(\.key)), changed) }
    }

    private static func clearOnMac(remaining: Set<String>, apps: Set<String>) {
        let checked = Date.now
        Task {
            let center = UNUserNotificationCenter.current()
            let gone = await center.deliveredNotifications().filter {
                let info = $0.request.content.userInfo
                guard let app = info["app"] as? String, let key = info["key"] as? String else { return false }
                // Anything newer than this check may not have been on the phone's list yet.
                return $0.date < checked && apps.contains(app) && !remaining.contains(key)
            }
            center.removeDeliveredNotifications(withIdentifiers: gone.map(\.request.identifier))
        }
    }

    private static func signature(_ item: PhoneNotification) -> String {
        // adb lists two times as "a/b". Without the key, both sources give the same result.
        [String(item.when.prefix { $0 != "/" }), item.title, item.text].joined(separator: "\u{0}")
    }

    // MARK: Buttons

    nonisolated static let copyAction = "copyCode"

    /// Every combination of buttons needs its own category.
    private static func category(canReply: Bool, hasCode: Bool) -> String {
        [canReply ? "reply" : "", hasCode ? "code" : ""].joined()
    }

    static func addButtons() {
        let reply = UNTextInputNotificationAction(
            identifier: "reply", title: "Reply", options: [],
            textInputButtonTitle: "Send", textInputPlaceholder: "Message")
        let copy = UNNotificationAction(identifier: copyAction, title: "Copy code", options: [])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(
                identifier: category(canReply: true, hasCode: false), actions: [reply], intentIdentifiers: []),
            UNNotificationCategory(
                identifier: category(canReply: false, hasCode: true), actions: [copy], intentIdentifiers: []),
            UNNotificationCategory(
                identifier: category(canReply: true, hasCode: true), actions: [copy, reply], intentIdentifiers: []),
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

    static func copy(_ code: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
    }

    static func showLowBattery(_ level: Int) {
        let content = UNMutableNotificationContent()
        content.title = "Phone battery low"
        content.body = "\(level)% left"
        content.sound = .default
        Task {
            // The same identifier, so there's only ever one of these.
            try? await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: "battery", content: content, trigger: nil))
        }
    }

    /// Contains the name or number, and stays in Notification Center until cleared.
    static func showMissedCall(from caller: String?) {
        let content = UNMutableNotificationContent()
        content.title = "Missed call"
        content.body = caller ?? "Unknown caller"
        content.sound = .default
        Task {
            try? await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    private static func showOnMac(_ item: PhoneNotification) {
        let content = UNMutableNotificationContent()
        content.title = AppStyle.name(of: item.app)
        content.subtitle = item.title
        content.body = item.text
        content.sound = .default
        content.threadIdentifier = item.app
        content.userInfo = ["app": item.app, "key": item.key, "conversation": item.conversation]
        let code = TextMonitor.loginCode(in: item.text)
        content.userInfo["code"] = code
        content.categoryIdentifier = category(canReply: item.canReply, hasCode: code != nil)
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

/// Decides when to warn about the battery: once at 20%, and again only after it has been charged.
struct BatteryWarning {
    private var hasWarned = false

    mutating func isNeeded(for info: PhoneInfo) -> Bool {
        guard let level = info.battery else { return false }
        if info.isCharging || level > 25 { hasWarned = false }
        guard level <= 20, !info.isCharging, !hasWarned else { return false }
        hasWarned = true
        return true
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

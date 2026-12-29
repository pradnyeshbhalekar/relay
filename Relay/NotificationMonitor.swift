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
    @ObservationIgnored private let adb = ADBClient()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var polling: Task<Void, Never>?
    /// What was already seen for each app. An app that isn't here hasn't been checked yet.
    @ObservationIgnored private var seen: [String: Set<String>] = [:]

    private static let savedKey = "notificationApps"
    private static let hiddenApps: Set = [
        "android", "com.android.systemui", "com.google.android.dialer",
    ]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        chosenApps = Set(defaults.stringArray(forKey: Self.savedKey) ?? AppStyle.startingApps)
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
        let asked = chosenApps
        // While the phone is disconnected there's nothing to do; the menu already says so.
        guard let snapshot = try? await adb.notifications(from: asked) else { return }
        if snapshot.apps != knownApps { knownApps.formUnion(snapshot.apps) }

        for app in asked where chosenApps.contains(app) {
            let current = snapshot.notifications.filter { $0.app == app && $0.isWorthShowing }
            let before = seen[app]
            // Apps often repost old notifications, so the content decides what's new.
            seen[app] = Set(current.map(Self.signature))
            guard let before else { continue }
            for item in current where !before.contains(Self.signature(item)) { onNew(item) }
        }
    }

    private static func signature(_ item: PhoneNotification) -> String {
        [item.key, item.when, item.title, item.text].joined(separator: "\u{0}")
    }

    private static func showOnMac(_ item: PhoneNotification) {
        let content = UNMutableNotificationContent()
        content.title = AppStyle.name(of: item.app)
        content.subtitle = item.title
        content.body = item.text
        content.sound = .default
        content.threadIdentifier = item.app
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

/// Names and simple icons, because adb can't provide the real ones.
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

    static func name(of app: String) -> String {
        if let name = known[app]?.name { return name }
        // com.application.zomato becomes Zomato.
        let generic: Set = ["com", "org", "net", "in", "co", "android", "app", "apps", "mobile", "mobileapp", "google", "application"]
        let parts = app.split(separator: ".").map(String.init)
        return (parts.first { !generic.contains($0) } ?? app).capitalized
    }

    /// Draws the icon as a file, which macOS takes over when the notification is shown.
    static func iconFile(for app: String) -> URL? {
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
        guard let tiff = image.tiffRepresentation,
            let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { return nil }
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        return (try? png.write(to: file)) == nil ? nil : file
    }
}

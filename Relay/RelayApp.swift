import SwiftUI
import UserNotifications

@main
struct RelayApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuView(monitor: delegate.monitor, notifications: delegate.notifications, texts: delegate.texts)
        } label: {
            MenuBarIcon(monitor: delegate.monitor)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarIcon: View {
    let monitor: PhoneMonitor

    var body: some View {
        Image(systemName: symbol).accessibilityLabel("Relay")
    }

    private var symbol: String {
        if monitor.hasChecked && !monitor.isConnected { return "phone.badge.waveform" }
        switch monitor.callState {
        case .ringing: return "phone.arrow.down.left.fill"
        case .calling, .onCall: return "phone.connection.fill"
        case .idle, .unknown: return "phone"
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let companion = Companion()
    private(set) lazy var monitor = PhoneMonitor(companion: companion)
    private(set) lazy var notifications = NotificationMonitor(companion: companion)
    private(set) lazy var texts = TextMonitor(companion: companion)
    private lazy var callWindow = IncomingCallWindow(monitor: monitor)

    func applicationDidFinishLaunching(_ notification: Notification) {
        monitor.onRinging = { [weak self] in self?.callWindow.show() }
        monitor.onRingingEnded = { [weak self] in self?.callWindow.close() }
        monitor.start()

        UNUserNotificationCenter.current().delegate = self
        NotificationMonitor.addReplyButton()
        Task { await notifications.askPermission() }
        notifications.start()
        companion.start()
    }

    // Runs when you send a reply from a notification.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let content = response.notification.request.content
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

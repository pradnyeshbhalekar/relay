import SwiftUI
import UserNotifications

@main
struct RelayApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuView(monitor: delegate.monitor, notifications: delegate.notifications)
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
    let monitor = PhoneMonitor()
    let notifications = NotificationMonitor()
    private lazy var callWindow = IncomingCallWindow(monitor: monitor)

    func applicationDidFinishLaunching(_ notification: Notification) {
        monitor.onRinging = { [weak self] in self?.callWindow.show() }
        monitor.onRingingEnded = { [weak self] in self?.callWindow.close() }
        monitor.start()

        UNUserNotificationCenter.current().delegate = self
        Task { await notifications.askPermission() }
        notifications.start()
    }

    // Shows banners even while Relay's own menu is open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

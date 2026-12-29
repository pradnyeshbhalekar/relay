import SwiftUI
import UserNotifications

@main
struct RelayApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuView(monitor: delegate.monitor)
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        Task { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
        monitor.onRinging = { caller, isNewCall in
            let content = UNMutableNotificationContent()
            content.title = "\(caller ?? "Unknown caller") is calling"
            content.body = "Open Relay in the menu bar to answer or hang up."
            content.sound = isNewCall ? .default : nil
            Task {
                try? await UNUserNotificationCenter.current().add(
                    UNNotificationRequest(identifier: "ringing", content: content, trigger: nil))
            }
        }
        // Otherwise macOS would keep the caller's name in Notification Center.
        monitor.onRingingEnded = {
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: ["ringing"])
            center.removeDeliveredNotifications(withIdentifiers: ["ringing"])
        }
        monitor.start()
    }

    // Shows the banner even while Relay's own menu is open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

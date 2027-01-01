import SwiftUI

/// The menu bar menu: how the phone is, the current call, and the quick actions. The rest is in the window.
struct MenuView: View {
    let monitor: PhoneMonitor
    let companion: Companion
    let codes: LoginCodes
    let showCall: () -> Void
    let showPairing: () -> Void
    let showWindow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            status
            if monitor.hasCall {
                CurrentCall(monitor: monitor, showCall: showCall)
            } else if monitor.wasNotAnswered {
                Text("Not answered").foregroundStyle(.secondary)
            }
            if let code = codes.latest { LoginCodeRow(code: code) }
            if companion.state == .notPaired {
                Button(action: showPairing) { Text("Pair phone").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .tint(.brand)
                    .controlSize(.large)
            } else if companion.state == .connected {
                QuickActions(monitor: monitor, companion: companion)
            }
            VStack(spacing: 8) {
                PhoneMusicRow(companion: companion)
                FileRows(companion: companion)
            }
            if let error = monitor.actionError { ErrorText(error.message) }
            Divider()
            HStack {
                Button("Open Relay", action: showWindow)
                Spacer()
                Button("Quit") { MenuBarStay.quit() }
                    .accessibilityLabel("Quit Relay")
            }
        }
        .padding(14)
        .frame(width: 320)
        .modifier(FileDrop(companion: companion))
    }

    private var status: some View {
        HStack(spacing: 8) {
            StatusDot(companion: companion)
            Text(companion.statusText).font(.headline)
            Spacer()
            if let info = companion.info, let level = info.battery {
                BatteryLabel(level: level, isCharging: info.isCharging)
            }
        }
    }
}

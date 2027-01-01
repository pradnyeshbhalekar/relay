import SwiftUI

struct HomePage: View {
    let monitor: PhoneMonitor
    let companion: Companion
    let codes: LoginCodes
    let showCall: () -> Void
    let showPairing: () -> Void

    var body: some View {
        VStack(spacing: 28) {
            status
            if monitor.hasCall { CurrentCall(monitor: monitor, showCall: showCall) }
            if let code = codes.latest { LoginCodeRow(code: code) }
            if companion.state == .notPaired {
                Button("Pair phone", action: showPairing)
                    .buttonStyle(.borderedProminent).tint(.brand).controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            } else if companion.state == .connected {
                QuickActions(monitor: monitor, companion: companion)
            }
            VStack(spacing: 8) {
                PhoneMusicRow(companion: companion)
                FileRows(companion: companion)
            }
            if let error = monitor.actionError, monitor.hasCall || !error.isAboutCalls { ErrorText(error.message) }
        }
        .frame(width: 320)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(FileDrop(companion: companion))
    }

    private var status: some View {
        VStack(spacing: 8) {
            PhonePicture(model: companion.phoneModel, isConnected: companion.state == .connected)
                .padding(.bottom, 8)
            Text(companion.statusText).font(.title.weight(.semibold))
            if let info = companion.info, let level = info.battery {
                BatteryLabel(level: level, isCharging: info.isCharging)
            } else if let hint {
                Text(hint).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var hint: String? {
        switch companion.state {
        case .connected: nil
        case .searching where companion.usesAway: "Check that it's on, and on this Wi-Fi or connected to the internet."
        case .searching: "Check that it's on, and on the same Wi-Fi as this Mac."
        case .notPaired: "Relay shows a code to scan with your phone."
        }
    }
}

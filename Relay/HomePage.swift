import SwiftUI

struct HomePage: View {
    let monitor: PhoneMonitor
    let companion: Companion
    let codes: LoginCodes
    let showCall: () -> Void
    let showPairing: () -> Void
    @State private var isDropping = false

    private var canSendFiles: Bool { monitor.info?.canShare == true && companion.fileProgress == nil }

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
            if let error = monitor.actionError, monitor.hasCall || !error.isAboutCalls { ErrorText(error.message) }
        }
        .frame(width: 320)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { files, _ in
            let files = files.filter(\.isFileURL)
            guard canSendFiles, !files.isEmpty else { return false }
            // Later, because it may ask about mobile data, and Finder waits for an answer to the drop.
            Task { Sending.files(files, to: companion) }
            return true
        } isTargeted: { isDropping = $0 && canSendFiles }
        .overlay {
            if isDropping {
                Label("Drop to send to your phone", systemImage: "arrow.down.doc").font(.title2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.regularMaterial)
                    .allowsHitTesting(false)
            }
        }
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

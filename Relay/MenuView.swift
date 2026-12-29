import SwiftUI

struct MenuView: View {
    let monitor: PhoneMonitor
    @State private var number = ""

    private var trimmedNumber: String {
        number.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canDial: Bool {
        monitor.isConnected && !monitor.isBusy && !trimmedNumber.isEmpty
            && monitor.callState != .ringing && monitor.callState != .onCall
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Phone") {
                Label(connectionText, systemImage: "circle.fill")
                    .foregroundStyle(monitor.isConnected ? .green : .secondary)
            }
            LabeledContent("Call", value: callText)

            HStack {
                TextField("Number, like +14155550123", text: $number)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(dial)
                Button("Dial", action: dial).disabled(!canDial)
            }

            HStack {
                Button { monitor.answer() } label: {
                    Label("Answer", systemImage: "phone.fill").frame(maxWidth: .infinity)
                }
                .tint(.green)
                .disabled(monitor.isBusy || monitor.callState != .ringing)

                Button { monitor.hangUp() } label: {
                    Label("Hang up", systemImage: "phone.down.fill").frame(maxWidth: .infinity)
                }
                .tint(.red)
                .disabled(monitor.isBusy
                    || (monitor.callState != .ringing && monitor.callState != .onCall))
            }
            .buttonStyle(.borderedProminent)

            if let error = monitor.connectionError ?? monitor.actionError {
                Text(error.message)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            Button("Quit Relay") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.plain)
        }
        .padding()
        .frame(width: 320)
    }

    private func dial() {
        guard canDial else { return }
        monitor.dial(trimmedNumber)
    }

    private var connectionText: String {
        guard monitor.hasChecked else { return "Checking…" }
        switch monitor.connectionError {
        case nil: return "Connected"
        case .adbMissing: return "adb missing"
        case .unauthorized: return "Unauthorized"
        case .multipleDevices: return "Too many devices"
        case .disconnected: return "Disconnected"
        default: return "Not responding"
        }
    }

    private var callText: String {
        switch monitor.callState {
        case .idle: "No call"
        case .ringing: "Ringing"
        case .onCall: "On a call"
        case .unknown: "Unknown"
        }
    }
}

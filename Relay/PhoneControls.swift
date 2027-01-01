import SwiftUI

// What both the window and the menu show: the battery, the current call and the quick actions.

struct BatteryLabel: View {
    let level: Int
    let isCharging: Bool

    var body: some View {
        Label("\(level)%", systemImage: symbol)
            .monospacedDigit()
            .foregroundStyle(level <= 20 && !isCharging ? .red : .secondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Battery \(level)%\(isCharging ? ", charging" : "")")
    }

    private var symbol: String {
        if isCharging { return "battery.100percent.bolt" }
        switch level {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

extension PhoneMonitor {
    var hasCall: Bool { [.ringing, .calling, .onCall].contains(callState) }
}

struct CurrentCall: View {
    let monitor: PhoneMonitor
    let showCall: () -> Void

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(monitor.caller ?? "Unknown caller").font(.headline).lineLimit(1).truncationMode(.middle)
                        status.foregroundStyle(.secondary).lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer()
                    if monitor.callState != .ringing {
                        Button("Show", action: showCall).help("Opens the call window, with hold and the keypad")
                    }
                }
                HStack { buttons }.disabled(monitor.isBusy)
            }
            .padding(6)
        }
    }

    @ViewBuilder private var status: some View {
        if monitor.callState == .ringing {
            Text(monitor.isSecondCall ? "Second call" : "Incoming call")
        } else if monitor.callState == .calling {
            Text("Calling…")
        } else if monitor.isOnHold {
            Text("On hold")
        } else if let start = monitor.callStart {
            Text(start, style: .timer).monospacedDigit()
        } else {
            Text("On a call")
        }
    }

    @ViewBuilder private var buttons: some View {
        if monitor.callState == .ringing {
            button("Decline", "phone.down.fill", .red) { monitor.decline() }
            button("Answer", "phone.fill", .green) { monitor.answer() }
        } else {
            if let audio = monitor.audio {
                toggle(audio.muted ? "Unmute" : "Mute", "mic.slash.fill", isOn: audio.muted) { monitor.setMuted(!audio.muted) }
                toggle(audio.speaker ? "Turn speaker off" : "Turn speaker on", "speaker.wave.3.fill", isOn: audio.speaker) {
                    monitor.setSpeaker(!audio.speaker)
                }
                .disabled(!audio.hasSpeaker)
            }
            button("Hang up", "phone.down.fill", .red) { monitor.hangUp() }
        }
    }

    private func button(_ title: String, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol).lineLimit(1).frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent)
            .tint(color)
    }

    private func toggle(_ title: String, _ symbol: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: { _ in action() })) { Image(systemName: symbol).frame(width: 18) }
            .toggleStyle(.button)
            .help(title)
            .accessibilityLabel(title)
    }
}

/// The newest login code, ready to copy.
struct LoginCodeRow: View {
    let code: LoginCodes.Code
    @State private var copied: LoginCodes.Code?

    var body: some View {
        GroupBox {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(code.code).font(.title2.weight(.semibold).monospacedDigit()).textSelection(.enabled)
                    Text("Login code from \(code.source)").font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).help(code.source)
                }
                Spacer()
                Button(copied == code ? "Copied" : "Copy") {
                    NotificationMonitor.copy(code.code)
                    copied = code
                }
                .accessibilityLabel("Copy login code")
            }
            .padding(6)
        }
    }
}

struct QuickActions: View {
    let monitor: PhoneMonitor
    let companion: Companion

    private var canShare: Bool { monitor.info?.canShare == true }
    private var isRinging: Bool { monitor.info?.isRinging == true }

    var body: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                button("Send files", "doc",
                    companion.fileHint ?? "They go to Downloads on the phone. You can also drop them here",
                    isOn: companion.canSendFiles) {
                    Sending.chooseFiles(for: companion)
                }
                button(monitor.justSent == .clipboard ? "Copied" : "Copy to phone", "doc.on.clipboard",
                    "Puts the text you copied on the phone's clipboard", isOn: canShare) {
                    if monitor.justSent != .clipboard { Sending.clipboard(with: monitor) }
                }
            }
            GridRow {
                // A double click would otherwise open the link twice on the phone.
                button(monitor.justSent == .link ? "Link sent" : "Send link", "link",
                    "Sends the web link you copied to the phone", isOn: monitor.info != nil) {
                    if monitor.justSent != .link { Sending.copiedLink(with: monitor) }
                }
                button(isRinging ? "Stop ringing" : "Ring phone", isRinging ? "bell.slash" : "bell",
                    "Plays the phone's alarm sound, even on silent", isOn: monitor.info != nil) {
                    monitor.setRinging(!isRinging)
                }
            }
            if let quiet = monitor.info?.doNotDisturb {
                GridRow {
                    button(quiet == .on ? "Turn off Do Not Disturb" : "Do Not Disturb", quiet == .on ? "moon.fill" : "moon",
                        "Silences the phone. Alarms and the people you allow still come through", isOn: true) {
                        monitor.setDoNotDisturb(quiet != .on)
                    }
                    .gridCellColumns(2)
                }
            }
        }
    }

    private func button(
        _ title: String, _ symbol: String, _ help: String, isOn: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).monospacedDigit().lineLimit(1).frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .disabled(!isOn)
        .help(help)
    }
}

/// Shown while the phone doesn't let Relay control calls.
struct AllowCalls: View {
    let companion: Companion

    var body: some View {
        HStack {
            Text("To control calls, connect a USB cable once.").foregroundStyle(.secondary)
            Spacer()
            Button("Allow calls") { companion.allowCalls() }.disabled(companion.isAllowingCalls)
        }
    }
}

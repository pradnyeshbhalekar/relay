import SwiftUI

struct SettingsPage: View {
    let notifications: NotificationMonitor
    @Bindable var clipboard: ClipboardSync
    @Bindable var codes: LoginCodes
    let showPairing: () -> Void

    var body: some View {
        Form {
            Section("Phone") { PhoneSettings(companion: notifications.companion, showPairing: showPairing) }
            Section("Clipboard") {
                Toggle("Copy to phone automatically", isOn: $clipboard.isOn)
                    .help("Sends any text you copy, except what password managers mark as private")
                if clipboard.needsPermission {
                    Hint("In System Settings > Privacy & Security, always allow Relay to paste from other apps.")
                }
            }
            Section("Login codes") {
                Toggle("Show login codes from texts", isOn: $codes.isOn)
                    .help("Your phone sends its latest texts to this Mac as they arrive, so Relay can find codes in them")
                HStack {
                    Hint(codes.hasAllowedHidden
                        ? "Allowed. Restart the phone to finish."
                        : "If Android hides codes in notifications, connect a USB cable and allow them once.")
                    Spacer()
                    if !codes.hasAllowedHidden {
                        Button("Allow hidden codes") { codes.allowHidden() }.disabled(codes.isAllowingHidden)
                            .help("Lets Relay on the phone read notifications Android marks as sensitive, and texts with codes right away")
                    }
                }
                if let error = codes.allowError { ErrorText(error.message) }
            }
            Section("Show notifications from") {
                if !notifications.isAllowed {
                    HStack {
                        Hint("Notifications are off for Relay. Turn them on in System Settings.")
                        Spacer()
                        Button("Open Settings") {
                            NSWorkspace.shared.open(
                                URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                        }
                    }
                }
                ForEach(notifications.listedApps, id: \.self) { app in
                    Toggle(isOn: Binding(
                        get: { notifications.chosenApps.contains(app) }, set: { notifications.setApp(app, isOn: $0) })) {
                        HStack {
                            AppIcon(app: app, size: 20)
                            Text(AppStyle.name(of: app)).lineLimit(1)
                        }
                    }
                }
            }
            Section("This Mac") { OpenAtLoginToggle() }
        }
        .formStyle(.grouped)
        .toggleStyle(BrandSwitch())
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }
}

/// Colors only the switches. Blue text on every button is hard to read on dark.
private struct BrandSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).toggleStyle(.switch).tint(.brand)
    }
}

private struct Hint: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

private struct PhoneSettings: View {
    @Bindable var companion: Companion
    let showPairing: () -> Void

    var body: some View {
        LabeledContent("Status") {
            HStack(spacing: 8) {
                StatusDot(companion: companion)
                Text(companion.statusText)
                if companion.state != .connected {
                    Button(companion.state == .notPaired ? "Pair phone" : "Pair again", action: showPairing)
                }
            }
        }
        if companion.state == .connected && companion.calls == nil {
            AllowCalls(companion: companion)
        }
        if let error = companion.setupError {
            ErrorText(error.message)
        }
        if companion.state != .notPaired {
            Toggle("Use away from home", isOn: $companion.usesAway)
                .help("Reaches the phone through Tailscale when it isn't on this network")
            if companion.usesAway && !companion.isAway { awayHint }
        }
    }

    @ViewBuilder private var awayHint: some View {
        if !Tailscale.isOnMac {
            Hint("Install Tailscale on this Mac, sign in and turn it on. [Get Tailscale](https://tailscale.com/download)")
        } else if let info = companion.info {
            Hint(info.hasTailscale
                ? "Ready. Relay switches to Tailscale when you leave."
                : "Now install Tailscale on the phone, sign in with the same account and turn it on.")
        }
    }
}

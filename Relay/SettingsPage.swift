import SwiftUI

struct SettingsPage: View {
    let monitor: PhoneMonitor
    let notifications: NotificationMonitor
    @Bindable var clipboard: ClipboardSync
    @Bindable var codes: LoginCodes
    @Bindable var pictures: NewPictures
    @Bindable var copies: PhoneCopies
    @Bindable var touchpad: Touchpad
    let showPairing: () -> Void
    @AppStorage(MenuBarStay.savedKey) private var staysInMenuBar = true
    @AppStorage(MacApps.savedKey) private var skipsOpenApps = true

    var body: some View {
        Form {
            Section("Phone") { PhoneSettings(companion: notifications.companion, showPairing: showPairing) }
            Section("Calls") {
                Toggle("Talk on this Mac", isOn: Binding(get: { monitor.talksOnMac }, set: { monitor.setTalksOnMac($0) }))
                Hint("Calls you pick up or dial on this Mac use its microphone and speakers. Calls you answer on the phone stay there. After the phone restarts, connect a USB cable or turn on Wireless debugging once.")
            }
            Section("Clipboard") {
                Toggle("Copy to phone automatically", isOn: $clipboard.isOn)
                    .help("Sends any text you copy, except what password managers mark as private")
                if clipboard.needsPermission {
                    Hint("In System Settings > Privacy & Security, always allow Relay to paste from other apps.")
                }
                Toggle("Copy from phone automatically", isOn: $copies.isOn)
                Hint("Text you copy on the phone goes to this Mac, except what the phone marks as sensitive. After the phone restarts, connect a USB cable or turn on Wireless debugging once.")
                if copies.isOn {
                    if copies.state == .starting {
                        Hint("Starting on the phone…")
                    } else if let error = copies.error {
                        HStack {
                            ErrorText(error.message)
                            Spacer()
                            Button("Try again") { copies.start() }
                        }
                    } else if monitor.info?.canWatchCopies == false {
                        Hint("Update Relay on your phone to use this.")
                    }
                }
            }
            Section("Touchpad") {
                Toggle("Use phone as touchpad", isOn: $touchpad.isOn)
                Hint("Move the pointer, click and type on this Mac from Mac controls in the phone app, on the same Wi-Fi. Anyone using your unlocked phone can then control this Mac.")
                if touchpad.status == .notAllowed {
                    HStack {
                        Hint("Allow Relay under Accessibility in System Settings.")
                        Spacer()
                        Button("Open Settings") {
                            NSWorkspace.shared.open(
                                URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                }
            }
            Section("New pictures on the phone") {
                Toggle("Show new screenshots", isOn: $pictures.showsScreenshots)
                Toggle("Show new photos", isOn: $pictures.showsPhotos)
                Hint("They appear in the corner of the screen for a moment, ready to drag, copy or save. This needs the same Wi-Fi, and Phone files turned on in Relay on the phone.")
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
                Toggle("Skip apps that are open on this Mac", isOn: $skipsOpenApps)
                    .help("For example, while WhatsApp is open on this Mac, only WhatsApp itself shows your messages. They stay listed in Relay")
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
            Section("This Mac") {
                Toggle("Keep in the menu bar when I quit", isOn: $staysInMenuBar)
                    .help("Cmd+Q and Quit in the Dock close the window, and calls and codes still come in. To quit completely, use Quit in the menu bar menu")
                OpenAtLoginToggle()
            }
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
                .help("Reaches the phone over the internet when it isn't on this network")
            Hint("Works over the internet for notifications, codes, texts and calls. Files and call sound need the same Wi-Fi. Turn it on at home first. It pauses when the phone's battery is low.")
        }
    }
}

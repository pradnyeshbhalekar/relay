import SwiftUI

struct MenuView: View {
    let monitor: PhoneMonitor
    let notifications: NotificationMonitor
    let texts: TextMonitor
    let clipboard: ClipboardSync
    let showCall: () -> Void
    let showPairing: () -> Void
    @State private var number = ""
    @State private var tab = Tab.phone

    private enum Tab { case phone, messages }

    private var trimmedNumber: String {
        number.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matches: [Contact] {
        guard !trimmedNumber.isEmpty else { return monitor.contacts }
        return monitor.contacts.filter {
            $0.name.localizedStandardContains(trimmedNumber) || $0.number.contains(trimmedNumber)
        }
    }

    private var hasCall: Bool {
        [.ringing, .calling, .onCall].contains(monitor.callState)
    }

    private var canDial: Bool {
        monitor.isConnected && !monitor.isBusy && !trimmedNumber.isEmpty
            && !hasCall
    }

    private var canText: Bool {
        texts.companion.state == .connected && PhoneNumber.isValidNumber(trimmedNumber)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Section", selection: $tab) {
                Text("Phone").tag(Tab.phone)
                Text("Messages").tag(Tab.messages)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch tab {
            case .phone: phone
            case .messages: MessagesView(texts: texts, monitor: monitor)
            }
        }
        .padding()
        .frame(width: 320)
        .task { await notifications.updatePermission() }
    }

    private var phone: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Phone") {
                HStack {
                    Label(connectionText, systemImage: "circle.fill")
                        .foregroundStyle(monitor.isConnected ? .green : .secondary)
                    if let info = monitor.info, let level = info.battery {
                        Spacer()
                        Label("\(level)%", systemImage: batterySymbol(level, isCharging: info.isCharging))
                            .foregroundStyle(level <= 20 && !info.isCharging ? .red : .secondary)
                            .accessibilityLabel("Battery \(level)%\(info.isCharging ? ", charging" : "")")
                    }
                }
            }
            LabeledContent("Call") {
                HStack {
                    Text(callText)
                    if let start = monitor.callStart {
                        Text(start, style: .timer).monospacedDigit().foregroundStyle(.secondary)
                    }
                    if monitor.callState == .calling || monitor.callState == .onCall {
                        Spacer()
                        Button("Show", action: showCall).help("Opens the call window, with hold and the keypad")
                    }
                }
            }
            if let audio = monitor.audio { audioButtons(audio) }

            HStack {
                TextField("Name or number", text: $number)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(dial)
                Button("Dial", action: dial).disabled(!canDial)
                Button("Text", action: text).disabled(!canText)
            }

            contactList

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
                .disabled(monitor.isBusy || !hasCall || monitor.isSecondCall)
            }
            .buttonStyle(.borderedProminent)

            if let error = monitor.connectionError ?? monitor.actionError ?? monitor.contactsError {
                Text(error.message)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            if let info = monitor.info {
                HStack {
                    Button { monitor.setRinging(!info.isRinging) } label: {
                        Label(info.isRinging ? "Stop ringing" : "Ring phone",
                            systemImage: info.isRinging ? "bell.slash.fill" : "bell.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .help("Plays the phone's alarm sound, even on silent")
                    Button { monitor.sendLink(NSPasteboard.general.string(forType: .string) ?? "") } label: {
                        Label(monitor.justSent == .link ? "Link sent" : "Send link", systemImage: "link")
                            .frame(maxWidth: .infinity)
                    }
                    .help("Sends the web link you copied to the phone")
                }
                .disabled(monitor.isBusy)
                if info.canShare {
                    shareButtons
                    Toggle("Copy to phone automatically", isOn: Binding(
                        get: { clipboard.isOn }, set: { clipboard.isOn = $0 }))
                        .help("Sends any text you copy, except what password managers mark as private")
                    if clipboard.needsPermission {
                        Text("In System Settings > Privacy & Security, always allow Relay to paste from other apps.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Menu("Notifications from…") {
                ForEach(notifications.listedApps, id: \.self) { app in
                    Toggle(AppStyle.name(of: app), isOn: Binding(
                        get: { notifications.chosenApps.contains(app) },
                        set: { notifications.setApp(app, isOn: $0) }))
                }
            }
            if !notifications.isAllowed {
                Text("Notifications are off for Relay. Turn them on in System Settings > Notifications.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            CompanionStatus(companion: notifications.companion, showPairing: showPairing)
            OpenAtLoginToggle()
            Button("Quit Relay") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.plain)
        }
    }

    private var shareButtons: some View {
        HStack {
            Button(action: copyToPhone) {
                Label(monitor.justSent == .clipboard ? "Copied" : "Copy to phone", systemImage: "doc.on.clipboard")
                    .frame(maxWidth: .infinity)
            }
            .help("Puts the text you copied on the phone's clipboard")
            .disabled(monitor.isBusy)
            Button(action: chooseFiles) {
                Label(notifications.companion.fileProgress.map { "Sending \(Int($0 * 100))%" } ?? "Send file…",
                    systemImage: "doc.fill")
                    .monospacedDigit()
                    .frame(maxWidth: .infinity)
            }
            .help("Saves files in Downloads on the phone")
            .disabled(notifications.companion.fileProgress != nil)
        }
    }

    private func copyToPhone() {
        let copied = NSPasteboard.general
        // Password managers mark what they copy this way.
        let isSecret = copied.types?.contains(.init("org.nspasteboard.ConcealedType")) == true
        monitor.copyToPhone(copied.string(forType: .string) ?? "", isSecret: isSecret)
    }

    private func chooseFiles() {
        let companion = notifications.companion
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.prompt = "Send"
        panel.message = "Choose files to send to your phone"
        // Relay has no Dock icon, so the window would otherwise open behind other apps.
        NSApp.activate()
        panel.begin { if $0 == .OK { companion.sendFiles(panel.urls) } }
    }

    private func batterySymbol(_ level: Int, isCharging: Bool) -> String {
        if isCharging { return "battery.100percent.bolt" }
        switch level {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    private func audioButtons(_ audio: CallAudio) -> some View {
        HStack {
            Toggle(isOn: Binding(get: { audio.speaker }, set: { monitor.setSpeaker($0) })) {
                Label("Speaker", systemImage: "speaker.wave.3.fill").frame(maxWidth: .infinity)
            }
            .disabled(monitor.isBusy || !audio.hasSpeaker)
            Toggle(isOn: Binding(get: { audio.muted }, set: { monitor.setMuted($0) })) {
                Label(audio.muted ? "Muted" : "Mute", systemImage: "mic.slash.fill").frame(maxWidth: .infinity)
            }
            .disabled(monitor.isBusy)
        }
        .toggleStyle(.button)
        .help("Changes the sound on the phone")
    }

    private var contactList: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Contacts").font(.headline)
                Spacer()
                Button { monitor.loadContacts() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Reload contacts from the phone")
                    .accessibilityLabel("Reload contacts")
                    .disabled(!monitor.isConnected)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(matches) { contact in
                        // Only fills in the number, so a stray click can't place a call.
                        Button { number = contact.number } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(contact.name).lineLimit(1)
                                    Text(contact.number).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if contact.isFavorite {
                                    Image(systemName: "star.fill").foregroundStyle(.yellow)
                                        .accessibilityLabel("Favorite")
                                }
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 180)
            .overlay {
                if matches.isEmpty {
                    Text("No matching contacts")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func dial() {
        guard canDial else { return }
        monitor.dial(trimmedNumber)
    }

    /// Opens the conversation. Nothing is sent until you press Send there.
    private func text() {
        guard canText else { return }
        texts.target = .init(numbers: [trimmedNumber])
        tab = .messages
    }

    private var connectionText: String {
        switch monitor.connectionError {
        case nil: return "Connected"
        case .notPaired: return "Not paired"
        default: return "Looking for phone…"
        }
    }

    private var callText: String {
        switch monitor.callState {
        case .idle: monitor.wasNotAnswered ? "Not answered" : "No call"
        case .calling: "Calling…"
        case .ringing: "\(monitor.caller ?? "Unknown caller") is calling"
        case .onCall: monitor.caller.map { "On a call with \($0)" } ?? "On a call"
        case .unknown: "Unknown"
        }
    }
}

private struct CompanionStatus: View {
    let companion: Companion
    let showPairing: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Phone app")
                Spacer()
                switch companion.state {
                case .connected: Label("Ready", systemImage: "circle.fill").foregroundStyle(.green)
                case .searching, .notPaired: EmptyView()
                }
                if companion.state != .connected {
                    Button(companion.state == .notPaired ? "Pair phone" : "Pair again", action: showPairing)
                }
            }
            if companion.state == .connected && companion.calls == nil {
                HStack {
                    Text("To control calls, connect a USB cable once.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Allow calls") { companion.allowCalls() }
                        .disabled(companion.isAllowingCalls)
                }
            }
            if let error = companion.setupError {
                Text(error.message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

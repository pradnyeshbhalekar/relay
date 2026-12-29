import SwiftUI

struct MenuView: View {
    let monitor: PhoneMonitor
    let notifications: NotificationMonitor
    @State private var number = ""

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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Phone") {
                Label(connectionText, systemImage: "circle.fill")
                    .foregroundStyle(monitor.isConnected ? .green : .secondary)
            }
            LabeledContent("Call", value: callText)

            HStack {
                TextField("Name or number", text: $number)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(dial)
                Button("Dial", action: dial).disabled(!canDial)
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
            OpenAtLoginToggle()
            Button("Quit Relay") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.plain)
        }
        .padding()
        .frame(width: 320)
        .task { await notifications.updatePermission() }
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
                    .disabled(!monitor.isConnected || monitor.isLoadingContacts)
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
                    Text(monitor.isLoadingContacts ? "Loading…" : "No matching contacts")
                        .foregroundStyle(.secondary)
                }
            }
        }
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
        case .idle: monitor.wasNotAnswered ? "Not answered" : "No call"
        case .calling: "Calling…"
        case .ringing: "\(monitor.caller ?? "Unknown caller") is calling"
        case .onCall: monitor.caller.map { "On a call with \($0)" } ?? "On a call"
        case .unknown: "Unknown"
        }
    }
}

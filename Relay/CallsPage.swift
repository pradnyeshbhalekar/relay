import SwiftUI

struct CallsPage: View {
    let monitor: PhoneMonitor
    let companion: Companion
    @Binding var number: String
    let showCall: () -> Void
    let text: (_ number: String) -> Void
    @FocusState private var isTyping: Bool
    @State private var lastDialed = Date.distantPast

    private var typed: String { number.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// A name on its own can't be called, but a number with a mistake gets an explanation.
    private var canDial: Bool {
        monitor.isConnected && !monitor.isBusy && !monitor.hasCall && typed.contains(where: \.isNumber)
    }
    private var matches: [Contact] {
        // The whole list stays while a contact is picked, so you can still pick another.
        guard !typed.isEmpty, !monitor.contacts.contains(where: { $0.number == typed }) else { return monitor.contacts }
        return monitor.contacts.filter { $0.name.localizedStandardContains(typed) || $0.number.contains(typed) }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                if monitor.hasCall {
                    CurrentCall(monitor: monitor, showCall: showCall)
                } else if monitor.isConnected && companion.calls == nil {
                    AllowCalls(companion: companion)
                    if let error = companion.setupError { ErrorText(error.message) }
                }
                dialer
                if let error = monitor.actionError, !error.isAboutSending {
                    ErrorText(error.message)
                } else if monitor.wasNotAnswered {
                    Text("Not answered").foregroundStyle(.secondary)
                }
            }
            .padding(16)
            Divider()
            contacts
        }
        .onAppear { isTyping = true }
        .toolbar {
            Button { monitor.loadContacts() } label: { Label("Reload contacts", systemImage: "arrow.clockwise") }
                .help("Reload contacts from the phone")
                .disabled(!monitor.isConnected)
        }
    }

    private var dialer: some View {
        HStack {
            TextField("Name or number", text: $number)
                .textFieldStyle(.roundedBorder)
                .focused($isTyping)
                .onSubmit(pressedReturn)
                .onExitCommand { number = "" }
            Button { dial() } label: { Label("Call", systemImage: "phone.fill") }
                .buttonStyle(.borderedProminent).tint(.green).disabled(!canDial)
            Button { text(typed) } label: { Label("Text", systemImage: "message.fill") }
                .disabled(companion.state != .connected || !PhoneNumber.isValidNumber(typed))
                .help("Opens the conversation. Nothing is sent until you press Send there.")
        }
        .controlSize(.large)
    }

    private var contacts: some View {
        // Only fills in the number, so a stray click can't place a call.
        List(matches) { contact in
            Button { number = contact.number; isTyping = true } label: { row(for: contact) }
                .buttonStyle(.plain)
                .accessibilityHint("Fills in the number")
        }
        .overlay { if matches.isEmpty { noContacts } }
    }

    private func row(for contact: Contact) -> some View {
        HStack {
            Text(contact.name).lineLimit(1)
            if contact.isFavorite {
                Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow).accessibilityLabel("Favorite")
            }
            Spacer()
            Text(contact.number).foregroundStyle(.secondary).monospacedDigit().layoutPriority(1)
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var noContacts: some View {
        if !monitor.contacts.isEmpty {
            ContentUnavailableView("No matching contacts", systemImage: "magnifyingglass")
        } else if !monitor.isConnected {
            ContentUnavailableView("Phone not connected", systemImage: "person.crop.circle")
        } else if let error = monitor.contactsError {
            ContentUnavailableView("Contacts are off", systemImage: "person.crop.circle", description: Text(error.message))
        } else {
            ContentUnavailableView("No contacts", systemImage: "person.crop.circle")
        }
    }

    private func dial() {
        // The phone takes a moment to report the new call, and a double press mustn't ask for another.
        guard canDial, Date.now.timeIntervalSince(lastDialed) > 2 else { return }
        lastDialed = .now
        monitor.dial(typed)
    }

    /// Calls a number. A name only gets its number filled in, if one person matches.
    private func pressedReturn() {
        // Holding the key down mustn't fill in a number and then call it.
        guard NSApp.currentEvent?.type != .keyDown || NSApp.currentEvent?.isARepeat == false else { return }
        if canDial {
            dial()
        } else if !typed.contains(where: \.isNumber), matches.count == 1 {
            number = matches[0].number
        }
    }
}

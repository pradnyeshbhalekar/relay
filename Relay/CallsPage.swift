import SwiftUI

struct CallsPage: View {
    let monitor: PhoneMonitor
    let companion: Companion
    @Binding var number: String
    let showCall: () -> Void
    let text: (_ number: String) -> Void
    @FocusState private var isTyping: Bool
    @State private var lastDialed = Date.distantPast
    @AppStorage("showsPastCalls") private var showsPastCalls = false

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

    private var typedName: String? { PhoneNumber.contactName(for: PhoneNumber.tidyNumber(typed), in: monitor.contacts) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Picker("Show", selection: $showsPastCalls) {
                    Text("Contacts").tag(false)
                    Text("Recent").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 16).padding(.vertical, 10)
                if showsPastCalls {
                    PastCallsList(monitor: monitor, companion: companion, number: $number)
                } else {
                    contacts
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            // Scrolls only if messages make it taller than the window.
            ScrollView { phone.padding(.horizontal, 20).padding(.vertical, 16) }
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: 290)
        }
        .onAppear { isTyping = true }
        .toolbar {
            Button { monitor.loadContacts() } label: { Label("Reload contacts", systemImage: "arrow.clockwise") }
                .help("Reload contacts from the phone")
                .disabled(!monitor.isConnected)
        }
    }

    private var phone: some View {
        VStack(spacing: 14) {
            if monitor.hasCall {
                CurrentCall(monitor: monitor, showCall: showCall)
            } else if monitor.isConnected && companion.calls == nil {
                AllowCalls(companion: companion)
                if let error = companion.setupError { ErrorText(error.message) }
            }
            display
            if let error = monitor.actionError, !error.isAboutSending {
                ErrorText(error.message)
            } else if monitor.wasNotAnswered {
                Text("Not answered").foregroundStyle(.secondary)
            }
            // The call window has its own keypad, which plays tones.
            if !monitor.hasCall { keypad }
            actions
            if !monitor.hasCall { talkHere }
        }
    }

    private var display: some View {
        VStack(spacing: 2) {
            TextField("Name or number", text: $number)
                .textFieldStyle(.plain)
                .font(.system(size: typed.count > 13 ? 18 : 25, weight: .medium).monospacedDigit())
                .multilineTextAlignment(.center)
                .focused($isTyping)
                .onSubmit(pressedReturn)
                .onExitCommand { number = "" }
                .frame(height: 34)
            // Always there, so the keypad doesn't move.
            Text(typedName ?? " ").font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var keypad: some View {
        Grid(horizontalSpacing: 18, verticalSpacing: 8) {
            ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["+", "0", "⌫"]], id: \.self) { row in
                GridRow { ForEach(row, id: \.self, content: key) }
            }
        }
    }

    private func key(_ key: String) -> some View {
        let isDelete = key == "⌫"
        return Button { press(key) } label: {
            VStack(spacing: 0) {
                if isDelete {
                    Image(systemName: "delete.left").font(.title3)
                } else {
                    Text(key).font(.system(size: 23, weight: .regular))
                    if let letters = Self.letters[key] {
                        Text(letters).font(.system(size: 9, weight: .semibold)).tracking(1.5).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 56, height: 56)
            .background(.primary.opacity(isDelete ? 0 : 0.08), in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(FadingButtonStyle())
        .buttonRepeatBehavior(isDelete ? .enabled : .disabled)
        .disabled(isDelete && number.isEmpty)
        .accessibilityLabel(isDelete ? "Delete" : key == "+" ? "Plus" : key)
    }

    private static let letters = [
        "2": "ABC", "3": "DEF", "4": "GHI", "5": "JKL", "6": "MNO", "7": "PQRS", "8": "TUV", "9": "WXYZ",
    ]

    private func press(_ key: String) {
        if key == "⌫" {
            number = String(number.dropLast())
        } else {
            // A name being searched for can't become part of a number.
            number = typed.contains(where: \.isLetter) ? key : typed + key
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button { text(typed) } label: { action("Text", "message.fill", .primary.opacity(0.08), .primary) }
                .disabled(companion.state != .connected || !PhoneNumber.isValidNumber(typed))
                .help("Opens the conversation. Nothing is sent until you press Send there.")
            Button { dial() } label: { action("Call", "phone.fill", .green, .white) }
                .disabled(!canDial)
        }
        .buttonStyle(FadingButtonStyle())
    }

    private var talkHere: some View {
        Toggle("Talk on this Mac", isOn: Binding(get: { monitor.talksOnMac }, set: { monitor.setTalksOnMac($0) }))
            .toggleStyle(.switch).controlSize(.small).tint(.brand)
            .disabled(monitor.isConnected && !monitor.canTalkOnMac)
            .help(companion.isAway ? "Call sound needs the same Wi-Fi as your phone"
                : "Calls you dial or accept on this Mac use its microphone and speakers")
    }

    private func action(_ title: String, _ symbol: String, _ fill: Color, _ color: Color) -> some View {
        Label(title, systemImage: symbol).font(.body.weight(.semibold)).foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(fill, in: Capsule())
            .contentShape(Capsule())
    }

    private var contacts: some View {
        // Only fills in the number, so a stray click can't place a call.
        List(matches) { contact in
            Button { number = contact.number; isTyping = true } label: { row(for: contact) }
                .buttonStyle(.plain)
                .listRowBackground(contact.number == typed ? RoundedRectangle(cornerRadius: 8).fill(Color.brand.opacity(0.18)) : nil)
                .accessibilityHint("Fills in the number")
        }
        .overlay { if matches.isEmpty { noContacts } }
    }

    private func row(for contact: Contact) -> some View {
        HStack {
            Avatar(name: contact.name, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(contact.name).lineLimit(1)
                Text(contact.number).font(.callout).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 4)
            if contact.isFavorite {
                Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow).accessibilityLabel("Favorite")
            }
        }
        .padding(.vertical, 4)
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

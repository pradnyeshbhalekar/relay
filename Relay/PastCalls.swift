import SwiftUI

/// A call from the phone's history.
struct PastCall: Decodable, Equatable, Identifiable, Sendable {
    enum Kind: String, Decodable, Sendable { case missed, incoming, outgoing, declined }
    let id, number: String
    let kind: Kind
    /// In milliseconds.
    let when: Double
    let seconds: Int

    var date: Date { Date(timeIntervalSince1970: when / 1000) }
}

struct PastCallsList: View {
    let monitor: PhoneMonitor
    let companion: Companion
    @Binding var number: String

    var body: some View {
        // Only fills in the number, like the contacts, so a stray click can't place a call.
        List(companion.pastCalls) { call in
            Button { number = call.number } label: { row(for: call) }
                .buttonStyle(.plain)
                .disabled(call.number.isEmpty)
                .listRowBackground(!call.number.isEmpty && call.number == number
                    ? RoundedRectangle(cornerRadius: 8).fill(Color.brand.opacity(0.18)) : nil)
                .accessibilityHint("Fills in the number")
        }
        .overlay { if companion.pastCalls.isEmpty { empty } }
        .onAppear { companion.pastCallViewers += 1 }
        .onDisappear { companion.pastCallViewers -= 1 }
    }

    private func name(of call: PastCall) -> String {
        if call.number.isEmpty { return "Hidden number" }
        return PhoneNumber.contactName(for: call.number, in: monitor.contacts) ?? call.number
    }

    private func row(for call: PastCall) -> some View {
        let isMissed = call.kind == .missed
        return HStack {
            Avatar(name: name(of: call), size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(name(of: call)).lineLimit(1).foregroundStyle(isMissed ? .red : .primary)
                Label(detail(of: call), systemImage: symbol(for: call.kind))
                    .font(.callout).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(call.date.shortText).font(.callout).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func detail(of call: PastCall) -> String {
        switch call.kind {
        case .missed: return "Missed"
        case .declined: return "Declined"
        case .outgoing where call.seconds == 0: return "Not answered"
        case .incoming, .outgoing:
            return Duration.seconds(call.seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
        }
    }

    private func symbol(for kind: PastCall.Kind) -> String {
        switch kind {
        case .missed, .incoming: "phone.arrow.down.left"
        case .outgoing: "phone.arrow.up.right"
        case .declined: "phone.down"
        }
    }

    @ViewBuilder private var empty: some View {
        if !monitor.isConnected {
            ContentUnavailableView("Phone not connected", systemImage: "clock")
        } else if companion.pastCallsFailed {
            ContentUnavailableView("Can't show recent calls", systemImage: "clock",
                description: Text("The phone couldn't read its list of calls."))
        } else if companion.mayReadPastCalls == false {
            ContentUnavailableView("Recent calls are off", systemImage: "clock",
                description: Text("On your phone, open Relay, then Settings > Permissions, and turn on Recent calls."))
        } else if companion.mayReadPastCalls == nil {
            ContentUnavailableView("No recent calls yet", systemImage: "clock",
                description: Text("If they don't show up, update Relay on your phone."))
        } else {
            ContentUnavailableView("No recent calls", systemImage: "clock")
        }
    }
}

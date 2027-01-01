import Foundation
import Observation

/// Follows the phone's calls and holds what the menu shows.
@MainActor @Observable
final class PhoneMonitor {
    private(set) var callState = CallState.unknown
    private(set) var incomingNumber: String?
    /// True while a second call rings during another call.
    private(set) var isSecondCall = false
    private(set) var connectionError: RelayError?
    private(set) var actionError: RelayError?
    private(set) var isBusy = false
    /// True for a few seconds after an outgoing call ends without being picked up.
    private(set) var wasNotAnswered = false
    private(set) var contacts: [Contact] = []
    private(set) var contactsError: RelayError?
    enum Sent { case link, clipboard }
    /// What the phone just got. Nil again after a few seconds.
    private(set) var justSent: Sent?

    @ObservationIgnored var onCallChanged: (_ previous: CallState, _ new: CallState) -> Void = { _, _ in }
    /// True if the current call was started from this Mac.
    @ObservationIgnored private(set) var dialedHere = false
    /// Called with the name or number of a caller you missed, or nil if it was hidden.
    @ObservationIgnored var onMissedCall: (_ caller: String?) -> Void = { _ in }
    @ObservationIgnored private let companion: Companion
    let sound: MacSound
    @ObservationIgnored private var clearResult: Task<Void, Never>?
    @ObservationIgnored private var clearSent: Task<Void, Never>?
    @ObservationIgnored private var activity: (any NSObjectProtocol)?

    init(companion: Companion, sound: MacSound? = nil) {
        self.companion = companion
        self.sound = sound ?? MacSound(companion: companion)
        companion.onCalls = { [weak self] in self?.refresh() }
        companion.hasContacts = { [weak self] in self?.contacts.isEmpty == false }
        companion.onContacts = { [weak self] in
            self?.contacts = $0 ?? []
            self?.contactsError = $0 == nil ? .contactsNotAllowed : nil
        }
        companion.onMissedCall = { [weak self] in
            guard let self else { return }
            onMissedCall(name(for: $0))
        }
    }

    var info: PhoneInfo? { companion.info }

    var audio: CallAudio? { callState == .onCall ? companion.audio : nil }

    /// When the current call was picked up.
    var callStart: Date? {
        guard callState == .onCall, let call = mainCall,
            let since = call.since, since > 0 else { return nil }
        // The phone's clock can be slightly ahead.
        return min(Date(timeIntervalSince1970: since / 1000), .now)
    }

    private var mainCall: PhoneCall? { PhoneStatus.mainCall(in: companion.calls ?? []) }

    var isOnHold: Bool { callState == .onCall && mainCall?.state == .held }
    var canHold: Bool { mainCall?.canHold == true }

    /// The call waiting on hold while you're on another one.
    var otherCall: PhoneCall? {
        guard callState == .onCall, let main = mainCall else { return nil }
        return companion.calls?.first { $0.state == .held && $0.id != main.id }
    }

    func name(of call: PhoneCall) -> String { name(for: call.number) ?? "Unknown caller" }

    private func name(for number: String) -> String? {
        number.isEmpty ? nil : PhoneNumber.contactName(for: number, in: contacts) ?? number
    }

    /// The caller's contact name, or their number if they aren't in contacts.
    var caller: String? {
        incomingNumber.flatMap(name)
    }

    var isConnected: Bool { companion.state == .connected }

    func start() {
        guard activity == nil else { return }
        // Stops macOS from slowing Relay down while the menu is closed.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Watching for calls")
        refresh()
    }

    func dial(_ number: String) {
        if !isBusy { dialedHere = true }
        perform({ try await $0.dial(number) })
    }

    func answer() {
        perform({ try await $0.answer() })
    }

    /// Declines the ringing call, and leaves any other call alone.
    func decline() {
        perform({ try await $0.decline() })
    }

    func hangUp() {
        // The button is off then too. Decline is the one for a second call.
        guard !isSecondCall else { return }
        perform({ try await $0.hangUp() })
    }

    func setRinging(_ isOn: Bool) {
        perform({ try await $0.setRinging(isOn) })
    }

    func sendLink(_ text: String) {
        perform({ [weak self] companion in
            try await companion.sendLink(text)
            self?.show(.link)
        })
    }

    func copyToPhone(_ text: String, isSecret: Bool) {
        perform({ [weak self] companion in
            try await companion.copyToPhone(text, isSecret: isSecret)
            self?.show(.clipboard)
        })
    }

    private func show(_ sent: Sent) {
        justSent = sent
        clearSent?.cancel()
        clearSent = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { justSent = nil }
        }
    }

    func setSpeaker(_ isOn: Bool) {
        perform({ try await $0.setSpeaker(isOn) })
    }

    func setHold(_ isOn: Bool) {
        guard let call = mainCall else { return }
        perform({ try await $0.setHold(isOn, call: call.id) })
    }

    /// Resuming one call makes the phone put the other on hold.
    func swap(to call: PhoneCall) {
        perform({ try await $0.setHold(false, call: call.id) })
    }

    func setOutput(_ output: CallAudio.Output) {
        perform({ try await $0.setOutput(output.id) })
    }

    /// Doesn't wait for the previous one, so fast typing isn't lost. The phone plays them in order.
    func sendTone(_ key: String) {
        guard let call = mainCall else { return }
        Task {
            do { try await companion.sendTone(key, call: call.id) } catch { actionError = error as? RelayError ?? .commandFailed }
        }
    }

    func setMuted(_ isOn: Bool) {
        perform({ try await $0.setMuted(isOn) })
    }

    /// Contacts stay in memory only, and are sent again each time the phone connects.
    func loadContacts() { companion.reloadContacts() }

    private func perform(_ action: @escaping @MainActor (Companion) async throws -> Void) {
        guard !isBusy else { return }
        isBusy = true
        actionError = nil
        Task {
            do {
                guard isConnected else { throw connectionError ?? .phoneNotFound }
                try await action(companion)
            } catch {
                actionError = error as? RelayError ?? .commandFailed
                dialedHere = false
            }
            isBusy = false
        }
    }

    private func refresh() {
        let previous = callState
        switch companion.state {
        case .connected: connectionError = nil
        case .searching: connectionError = .phoneNotFound
        case .notPaired: connectionError = .notPaired
        }
        if let calls = companion.calls {
            let status = PhoneStatus(calls: calls)
            callState = status.callState
            isSecondCall = status.isSecondCall
            incomingNumber = status.incomingNumber
        } else {
            callState = .unknown
            isSecondCall = false
            incomingNumber = nil
        }
        guard callState != previous else { return }

        clearResult?.cancel()
        wasNotAnswered = previous == .calling && callState == .idle
        if wasNotAnswered {
            clearResult = Task {
                try? await Task.sleep(for: .seconds(10))
                if !Task.isCancelled { wasNotAnswered = false }
            }
        }
        if callState == .ringing { actionError = nil }
        if callState != .onCall { sound.callEnded() }
        onCallChanged(previous, callState)
        if callState != .calling { dialedHere = false }
    }
}

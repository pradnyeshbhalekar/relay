import Foundation
import Observation
import os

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
    enum CallEnd { case notAnswered, ended }
    /// Called with the other person's name or number when a call you dialed here or talked on here is over.
    @ObservationIgnored var onCallOver: (_ end: CallEnd, _ person: String?) -> Void = { _, _ in }
    @ObservationIgnored private var callNumber = ""
    @ObservationIgnored private var hungUpHere = false
    @ObservationIgnored private let companion: Companion
    let sound: MacSound
    /// Whether calls you dial or accept on this Mac also use its microphone and speakers.
    private(set) var talksOnMac: Bool
    /// The current call moves to this Mac as soon as it's picked up.
    private(set) var movesToMac = false
    @ObservationIgnored private let ringback: any RingPlayer
    @ObservationIgnored private var isRingingBack = false
    @ObservationIgnored private let defaults: UserDefaults
    private static let savedKey = "talksOnMac"
    private static let log = Logger(subsystem: "local.relay.Relay", category: "calls")
    @ObservationIgnored private var clearResult: Task<Void, Never>?
    @ObservationIgnored private var clearSent: Task<Void, Never>?
    @ObservationIgnored private var activity: (any NSObjectProtocol)?

    init(
        companion: Companion, sound: MacSound? = nil, ringback: (any RingPlayer)? = nil, defaults: UserDefaults = .standard
    ) {
        self.companion = companion
        self.defaults = defaults
        talksOnMac = defaults.bool(forKey: Self.savedKey)
        self.sound = sound ?? MacSound(companion: companion)
        self.ringback = ringback ?? RingbackTone()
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
        if talksOnMac { sound.askForMicrophone() }
        refresh()
    }

    func dial(_ number: String) {
        if !isBusy {
            dialedHere = true
            callNumber = number
            hungUpHere = false
            planMove()
        }
        perform({ try await $0.dial(number) })
    }

    func answer() {
        if !isBusy {
            planMove()
            callNumber = incomingNumber ?? ""
            hungUpHere = false
        }
        perform({ try await $0.answer() })
    }

    /// Chooses where to talk. It can still change until the call is picked up.
    func setTalksOnMac(_ isOn: Bool) {
        talksOnMac = isOn
        defaults.set(isOn, forKey: Self.savedKey)
        if callState == .calling { movesToMac = isOn }
        updateRingback()
        if isOn { sound.askForMicrophone() }
        if isOn && !isSecondCall && callState != .onCall && canTalkOnMac { sound.prepare() }
    }

    /// Call sound needs the same Wi-Fi.
    var canTalkOnMac: Bool { isConnected && !companion.isAway }

    private func planMove() {
        movesToMac = talksOnMac && canTalkOnMac
        if movesToMac && !isSecondCall { sound.prepare() }
    }

    /// Declines the ringing call, and leaves any other call alone.
    func decline() {
        perform({ try await $0.decline() })
    }

    func hangUp() {
        // The button is off then too. Decline is the one for a second call.
        guard !isSecondCall else { return }
        guard !isBusy else { return }
        // Before asking, because the call can end before the phone's answer arrives.
        hungUpHere = true
        perform({ [weak self] in
            do { try await $0.hangUp() } catch {
                self?.hungUpHere = false
                throw error
            }
        })
    }

    func setRinging(_ isOn: Bool) {
        perform({ try await $0.setRinging(isOn) })
    }

    func setDoNotDisturb(_ isOn: Bool) {
        perform({ try await $0.setDoNotDisturb(isOn) })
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
                // The phone may have started the call and only failed to say so.
                if callState != .calling {
                    dialedHere = false
                    movesToMac = false
                }
            }
            isBusy = false
        }
    }

    /// Plays while a call that will move here is going out. Otherwise you hear it on the phone.
    private func updateRingback() {
        let shouldRing = callState == .calling && movesToMac && canTalkOnMac && !isSecondCall
        guard shouldRing != isRingingBack else { return }
        isRingingBack = shouldRing
        if shouldRing { _ = ringback.play() } else { ringback.stop() }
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
        if callState == .ringing {
            actionError = nil
            if talksOnMac && !isSecondCall && canTalkOnMac { sound.prepare() }
        }
        let wasHere = sound.state != .off
        // Before the sound moves here, so that it isn't heard over the first words.
        updateRingback()
        if callState != .onCall { sound.callEnded() }
        if callState == .onCall && movesToMac { sound.start(isNewCall: true) }
        if callState != .calling { movesToMac = false }
        onCallChanged(previous, callState)
        if callState == .idle && (previous == .calling || previous == .onCall) {
            // Says nothing about who it was.
            Self.log.notice("Call over. Answered: \(previous == .onCall), dialed here: \(self.dialedHere), sound here: \(wasHere), hung up here: \(self.hungUpHere)")
            if dialedHere || wasHere {
                onCallOver(wasNotAnswered && !hungUpHere ? .notAnswered : .ended, name(for: callNumber))
            }
        }
        if callState != .calling && callState != .onCall { dialedHere = false }
    }
}

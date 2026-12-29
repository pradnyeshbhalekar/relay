import Foundation
import Observation

/// Checks the phone regularly and holds what the menu shows.
@MainActor @Observable
final class PhoneMonitor {
    private(set) var callState = CallState.unknown
    private(set) var incomingNumber: String?
    /// True while a second call rings during another call.
    private(set) var isSecondCall = false
    private(set) var connectionError: ADBError?
    private(set) var actionError: ADBError?
    private(set) var hasChecked = false
    private(set) var isBusy = false
    /// True for a few seconds after an outgoing call ends without being picked up.
    private(set) var wasNotAnswered = false
    private(set) var contacts: [Contact] = []
    private(set) var contactsError: ADBError?
    private(set) var isLoadingContacts = false
    /// True for a few seconds after the phone gets a link.
    private(set) var linkWasSent = false

    @ObservationIgnored var onRinging: () -> Void = {}
    @ObservationIgnored var onRingingEnded: () -> Void = {}
    /// Called with the name or number of a caller you missed, or nil if it was hidden.
    @ObservationIgnored var onMissedCall: (_ caller: String?) -> Void = { _ in }
    @ObservationIgnored private let adb = ADBClient()
    @ObservationIgnored private let companion: Companion?
    @ObservationIgnored private var latestCheck = 0
    @ObservationIgnored private var clearResult: Task<Void, Never>?
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var activity: (any NSObjectProtocol)?

    /// Everything goes through the companion app when it can control calls. adb is the backup.
    init(companion: Companion? = nil) {
        self.companion = companion
        companion?.onCalls = { [weak self] in
            guard let self, polling != nil else { return }
            Task { await self.refresh() }
        }
        companion?.onContacts = { [weak self] in
            self?.contacts = $0
            self?.contactsError = nil
        }
        companion?.onMissedCall = { [weak self] in
            guard let self else { return }
            onMissedCall(name(for: $0))
        }
    }

    var info: PhoneInfo? { companion?.info }

    /// Speaker and Mute need the companion app, so these are nil with adb.
    var audio: CallAudio? { callState == .onCall ? companion?.audio : nil }

    /// When the current call was picked up.
    var callStart: Date? {
        guard callState == .onCall, let call = PhoneStatus.mainCall(in: companion?.calls ?? []),
            let since = call.since, since > 0 else { return nil }
        // The phone's clock can be slightly ahead.
        return min(Date(timeIntervalSince1970: since / 1000), .now)
    }

    private func name(for number: String) -> String? {
        number.isEmpty ? nil : ADBClient.contactName(for: number, in: contacts) ?? number
    }

    /// adb can't choose which call to end, but the companion app can.
    var canDecline: Bool { !isSecondCall || companion?.calls != nil }

    /// The caller's contact name, or their number if they aren't in contacts.
    var caller: String? {
        incomingNumber.flatMap(name)
    }

    var isConnected: Bool { hasChecked && connectionError == nil }

    func start() {
        guard polling == nil else { return }
        // Stops macOS from slowing the checks down while the menu is closed.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Watching for calls")
        polling = Task {
            while !Task.isCancelled {
                await refresh()
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }

    func dial(_ number: String) {
        perform({ try await $0.dial(number) }, adb: { try await $0.dial(number) })
    }

    func answer() {
        perform({ try await $0.answer() }, adb: { try await $0.answer() })
    }

    /// Declines the ringing call, and leaves any other call alone.
    func decline() {
        guard canDecline else { return actionError = .secondCallRinging }
        perform({ try await $0.decline() }, adb: { try await $0.hangUp() })
    }

    func hangUp() {
        guard !isSecondCall else { return actionError = .secondCallRinging }
        perform({ try await $0.hangUp() }, adb: { try await $0.hangUp() })
    }

    func setRinging(_ isOn: Bool) {
        perform({ try await $0.setRinging(isOn) }, adb: { _ in throw ADBError.phoneNotFound })
    }

    func sendLink(_ text: String) {
        perform({ [weak self] companion in
            try await companion.sendLink(text)
            self?.linkWasSent = true
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                self?.linkWasSent = false
            }
        }, adb: { _ in throw ADBError.phoneNotFound })
    }

    func setSpeaker(_ isOn: Bool) {
        perform({ try await $0.setSpeaker(isOn) }, adb: { _ in throw ADBError.audioNotChanged })
    }

    func setMuted(_ isOn: Bool) {
        perform({ try await $0.setMuted(isOn) }, adb: { _ in throw ADBError.audioNotChanged })
    }

    /// Contacts stay in memory only, and are read again each time the phone reconnects.
    func loadContacts() {
        guard !isLoadingContacts else { return }
        if let companion, companion.hasContacts { return companion.reloadContacts() }
        isLoadingContacts = true
        contactsError = nil
        Task {
            do {
                contacts = try await adb.contacts()
            } catch where companion?.hasContacts != true {
                contactsError = companion?.calls == nil ? Self.adbError(error) : .contactsNotAllowed
            } catch {}
            isLoadingContacts = false
        }
    }

    /// Uses one route only, so a call can never be placed twice.
    private func perform(
        _ action: @escaping @MainActor (Companion) async throws -> Void,
        adb backup: @escaping @Sendable (ADBClient) async throws -> Void
    ) {
        guard !isBusy else { return }
        isBusy = true
        actionError = nil
        Task {
            do {
                if let companion, companion.calls != nil {
                    try await action(companion)
                } else {
                    try await backup(adb)
                }
            } catch { actionError = Self.adbError(error) }
            await refresh()
            isBusy = false
        }
    }

    private func refresh() async {
        latestCheck += 1
        let check = latestCheck
        let result: Result<PhoneStatus, ADBError>
        if let calls = companion?.calls {
            result = .success(PhoneStatus(calls: calls))
        } else {
            do { result = .success(try await adb.status()) } catch { result = .failure(statusError(error)) }
        }
        // A newer check has started, so this answer may be out of date.
        guard check == latestCheck else { return }

        let previous = callState
        let wasConnected = isConnected
        switch result {
        case .success(let status):
            connectionError = nil
            callState = status.callState
            // Also true if a call was already going when the ringing started.
            isSecondCall = callState == .ringing
                && (status.isSecondCall || previous == .onCall || isSecondCall)
            switch callState {
            case .ringing: incomingNumber = status.incomingNumber
            // adb only knows the number while it rings, so keep showing who called.
            case .onCall: incomingNumber = status.incomingNumber ?? incomingNumber
            case .idle, .calling, .unknown: incomingNumber = nil
            }
        case .failure(let error):
            connectionError = error
            callState = .unknown
            isSecondCall = false
            incomingNumber = nil
        }
        hasChecked = true
        if isConnected && !wasConnected { loadContacts() }
        if callState != previous {
            clearResult?.cancel()
            wasNotAnswered = previous == .calling && callState == .idle
            if wasNotAnswered {
                clearResult = Task {
                    try? await Task.sleep(for: .seconds(10))
                    if !Task.isCancelled { wasNotAnswered = false }
                }
            }
        }
        if callState == .ringing {
            if previous != .ringing {
                actionError = nil
                onRinging()
            }
        } else if previous == .ringing {
            onRingingEnded()
        }
    }

    /// Once paired, Wi-Fi is the way back, not adb.
    private func statusError(_ error: any Error) -> ADBError {
        let error = Self.adbError(error)
        let isPaired = companion.map { $0.state != .notPaired } ?? false
        return isPaired && (error == .disconnected || error == .adbMissing) ? .phoneNotFound : error
    }

    private static func adbError(_ error: any Error) -> ADBError {
        error as? ADBError ?? .commandFailed
    }
}

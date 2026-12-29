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

    @ObservationIgnored var onRinging: () -> Void = {}
    @ObservationIgnored var onRingingEnded: () -> Void = {}
    @ObservationIgnored private let adb = ADBClient()
    @ObservationIgnored private var latestCheck = 0
    @ObservationIgnored private var clearResult: Task<Void, Never>?
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var activity: (any NSObjectProtocol)?

    /// The caller's contact name, or their number if they aren't in contacts.
    var caller: String? {
        incomingNumber.map { ADBClient.contactName(for: $0, in: contacts) ?? $0 }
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

    func dial(_ number: String) { perform { try await $0.dial(number) } }
    func answer() { perform { try await $0.answer() } }
    func hangUp() {
        guard !isSecondCall else { return actionError = .secondCallRinging }
        perform { try await $0.hangUp() }
    }

    /// Contacts stay in memory only, and are read again each time the phone reconnects.
    func loadContacts() {
        guard !isLoadingContacts else { return }
        isLoadingContacts = true
        contactsError = nil
        Task {
            do { contacts = try await adb.contacts() } catch { contactsError = Self.adbError(error) }
            isLoadingContacts = false
        }
    }

    private func perform(_ action: @escaping @Sendable (ADBClient) async throws -> Void) {
        guard !isBusy else { return }
        isBusy = true
        actionError = nil
        Task {
            do { try await action(adb) } catch { actionError = Self.adbError(error) }
            await refresh()
            isBusy = false
        }
    }

    private func refresh() async {
        latestCheck += 1
        let check = latestCheck
        let result: Result<PhoneStatus, ADBError>
        do { result = .success(try await adb.status()) } catch { result = .failure(Self.adbError(error)) }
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
            case .onCall: break  // Keep showing who called after answering.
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

    private static func adbError(_ error: any Error) -> ADBError {
        error as? ADBError ?? .commandFailed
    }
}

import Foundation
import Observation

/// While it's on, text you copy on the phone also goes to this Mac's clipboard. Android only lets adb's own
/// account notice copies, so this needs a helper on the phone, which has to be started after each restart.
@MainActor @Observable
final class PhoneCopies {
    enum State: Equatable { case off, starting, on }

    var isOn: Bool {
        didSet {
            guard isOn != oldValue else { return }
            defaults.set(isOn, forKey: Self.savedKey)
            if isOn { start() } else { stop() }
        }
    }
    private(set) var state = State.off
    private(set) var error: RelayError?

    @ObservationIgnored private let companion: Companion
    @ObservationIgnored private let clipboard: ClipboardSync
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let startHelper: (_ secret: String) async throws -> Void
    /// Tells the current attempt apart from an earlier one that is still finishing.
    @ObservationIgnored private var attempt = 0

    private static let savedKey = "copiesFromPhone"

    init(
        companion: Companion, clipboard: ClipboardSync, defaults: UserDefaults = .standard,
        startHelper: @escaping (_ secret: String) async throws -> Void = { try await PhoneSetup.startCopyHelper(secret: $0) }
    ) {
        self.companion = companion
        self.clipboard = clipboard
        self.defaults = defaults
        self.startHelper = startHelper
        isOn = defaults.bool(forKey: Self.savedKey)
        companion.onReady = { [weak self] in self?.start() }
        companion.onCopy = { [weak self] in if self?.isOn == true { self?.clipboard.take($0) } }
        companion.onCopiesEnded = { [weak self] in
            guard let self, state == .on else { return }
            state = .off
            error = .copyHelperMissing
        }
        companion.onLeft = { [weak self] in
            guard let self else { return }
            attempt += 1
            state = .off
            error = nil
        }
    }

    /// Also used to try again.
    func start() {
        guard isOn, state == .off, companion.info?.canWatchCopies == true else { return }
        attempt += 1
        let attempt = attempt
        state = .starting
        error = nil
        Task {
            do {
                try await connect()
                guard attempt == self.attempt else { return }
                state = .on
            } catch {
                guard attempt == self.attempt else { return }
                state = .off
                self.error = error as? RelayError ?? .commandFailed
            }
        }
    }

    private func stop() {
        attempt += 1
        state = .off
        error = nil
        guard companion.info?.canWatchCopies == true else { return }
        Task { try? await companion.watchCopies(false) }
    }

    private func connect() async throws {
        do { return try await companion.watchCopies(true) } catch RelayError.copyHelperMissing {
            // adb can't reach the phone from somewhere else.
            if companion.isAway { throw RelayError.copyHelperMissing }
        }
        let secret = PhoneSetup.newSecret()
        do { try await startHelper(secret) } catch RelayError.soundHelperMissing { throw RelayError.copyHelperMissing }
        try await companion.saveCopySecret(secret)
        for _ in 1...10 {
            try await Task.sleep(for: .milliseconds(500))
            // Turned off in the meantime.
            guard isOn else { return }
            do { return try await companion.watchCopies(true) } catch RelayError.copyHelperMissing {}
        }
        throw RelayError.copyHelperFailed
    }
}

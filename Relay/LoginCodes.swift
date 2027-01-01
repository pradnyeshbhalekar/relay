import Foundation
import Observation

/// Keeps the newest login code from a text or notification for a few minutes. In memory only.
@MainActor @Observable
final class LoginCodes {
    struct Code: Equatable, Sendable {
        let code: String
        /// The sender or app it came from.
        let source: String
        /// The whole message, to recognize it when it arrives both as a text and as a notification.
        let message: String
        let date: Date
    }

    /// Texts are only watched for codes while this is on.
    var isOn: Bool {
        didSet {
            defaults.set(isOn, forKey: Self.savedKey)
            texts.watchesForCodes = isOn
            if !isOn { latest = nil }
        }
    }
    private(set) var latest: Code?
    private(set) var isAllowingHidden = false
    private(set) var hasAllowedHidden = false
    private(set) var allowError: RelayError?

    /// Called for codes that only came as a text. Notifications already show their own.
    @ObservationIgnored var onTextCode: (Code) -> Void = { _ in }
    @ObservationIgnored private let texts: TextMonitor
    @ObservationIgnored private let defaults: UserDefaults
    /// Codes that have only come one way so far, as a text or as a notification.
    @ObservationIgnored private var unmatched: [(code: Code, isText: Bool)] = []
    @ObservationIgnored private var lastText = Date.distantPast
    @ObservationIgnored private var expiry: Task<Void, Never>?

    private static let savedKey = "showLoginCodes"
    /// Most codes stop working after about this long.
    nonisolated static let lifetime: TimeInterval = 600

    init(texts: TextMonitor, defaults: UserDefaults = .standard) {
        self.texts = texts
        self.defaults = defaults
        isOn = defaults.object(forKey: Self.savedKey) as? Bool ?? true
    }

    func start() {
        texts.onNewText = { [weak self] message, sender in
            guard let self, isOn, let code = TextMonitor.loginCode(in: message.text) else { return }
            lastText = .now
            let new = Code(code: code, source: sender, message: message.text, date: message.sentAt)
            if add(new, isText: true) { onTextCode(new) }
        }
        texts.watchesForCodes = isOn
    }

    /// False if this message was already shown because it came as a text first.
    func takeNotification(_ item: PhoneNotification) -> Bool {
        guard isOn, let code = item.loginCode else { return true }
        let source = item.title.isEmpty ? AppStyle.name(of: item.app) : item.title
        return add(
            Code(code: code, source: source, message: item.text, date: min(item.time ?? .now, .now)), isText: false)
    }

    /// Whether the code Android hid in a notification came as a text around the same time instead.
    func cameAsText(_ item: PhoneNotification) async -> Bool {
        guard isOn, item.app == "com.google.android.apps.messaging" else { return false }
        let arrived = Date.now
        // The phone takes a moment to let Relay see the text.
        for _ in 0..<10 {
            if lastText > arrived.addingTimeInterval(-5) { return true }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return lastText > arrived.addingTimeInterval(-5)
    }

    /// False if the same message already came the other way.
    private func add(_ new: Code, isText: Bool) -> Bool {
        func words(_ text: String) -> [Substring] { text.split(whereSeparator: \.isWhitespace) }
        unmatched.removeAll { Date.now.timeIntervalSince($0.code.date) > Self.lifetime }
        // Each one only cancels out one of the other kind, so a code that's sent again still shows.
        if let match = unmatched.firstIndex(where: {
            $0.isText != isText && words($0.code.message) == words(new.message)
        }) {
            unmatched.remove(at: match)
            return false
        }
        unmatched.append((new, isText))
        // An old notification can come in after a long time without a connection.
        guard Date.now.timeIntervalSince(new.date) < Self.lifetime else { return true }
        guard latest.map({ $0.date <= new.date }) ?? true else { return true }
        latest = new
        expiry?.cancel()
        expiry = Task {
            try? await Task.sleep(for: .seconds(max(0, new.date.timeIntervalSinceNow + Self.lifetime)))
            if !Task.isCancelled { latest = nil }
        }
        return true
    }

    /// Android hides codes from apps like Relay. Only adb can turn that off, with the phone on a cable.
    func allowHidden() {
        guard !isAllowingHidden else { return }
        isAllowingHidden = true
        allowError = nil
        Task {
            do {
                try await PhoneSetup.allowHiddenCodes()
                hasAllowedHidden = true
            } catch { allowError = error as? RelayError ?? .commandFailed }
            isAllowingHidden = false
        }
    }
}

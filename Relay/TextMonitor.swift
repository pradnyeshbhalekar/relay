import Foundation
import Observation

/// One text conversation. Kept in memory only.
struct TextChat: Decodable, Identifiable, Equatable, Sendable {
    struct Message: Decodable, Identifiable, Equatable, Sendable {
        let id, text: String
        /// In milliseconds, as Android counts it.
        let date: Double
        let isMine, hasFailed: Bool

        var sentAt: Date { Date(timeIntervalSince1970: date / 1000) }
    }

    let id: String
    let numbers: [String]
    let messages: [Message]
}

/// Holds the texts shown on the Messages page, and sends new ones.
@MainActor @Observable
final class TextMonitor {
    /// Who the open conversation is with.
    struct Target: Equatable {
        let numbers: [String]
        var id: String { numbers.joined(separator: ",") }
        /// Businesses often send from a name, which can't be texted back. Groups aren't supported.
        var number: String? {
            guard numbers.count == 1, let number = numbers.first.map(PhoneNumber.tidyNumber),
                PhoneNumber.isValidNumber(number) else { return nil }
            return number
        }
    }

    private(set) var chats: [TextChat] = []
    private(set) var hasLoaded = false
    private(set) var loadError: RelayError?
    private(set) var sendError: RelayError?
    private(set) var isSending = false
    /// How many views show texts right now. Counted, because a new one can appear before the old one goes.
    var viewers = 0 {
        didSet { companion.wantsTexts = viewers > 0 }
    }
    var target: Target? {
        didSet { if target != oldValue { sendError = nil } }
    }
    /// True when a conversation was opened to write something, rather than by moving through the list.
    @ObservationIgnored var wantsTyping = false
    /// One draft per person, so a draft can't end up with someone else.
    private var drafts: [String: String] = [:]

    @ObservationIgnored let companion: Companion

    init(companion: Companion) {
        self.companion = companion
        companion.onTexts = { [weak self] in self?.take($0) }
    }

    var draft: String {
        get { target.flatMap { drafts[$0.id] } ?? "" }
        set { if let target { drafts[target.id] = newValue } }
    }

    var openChat: TextChat? {
        guard let target else { return nil }
        return chats.first { $0.numbers == target.numbers } ?? chats.first {
            guard let number = target.number, $0.numbers.count == 1 else { return false }
            return PhoneNumber.isSameNumber($0.numbers[0], number)
        }
    }

    var openMessages: [TextChat.Message] { openChat?.messages ?? [] }

    var canSend: Bool {
        companion.state == .connected && !isSending && target?.number != nil
            && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func reload() { companion.reloadTexts() }

    /// Sends once. If the result is unclear the draft stays, with a warning instead of a retry.
    func send() async {
        guard canSend, let target, let number = target.number else { return }
        let text = draft
        isSending = true
        sendError = nil
        var problem: RelayError?
        do { try await companion.sendText(text, to: number) } catch { problem = error as? RelayError ?? .commandFailed }
        isSending = false
        if problem == nil && drafts[target.id] == text { drafts[target.id] = nil }
        if self.target == target { sendError = problem }
    }

    private func take(_ result: Result<[TextChat], RelayError>) {
        switch result {
        case .success(let new):
            chats = new
            hasLoaded = true
            loadError = nil
        case .failure(let error):
            loadError = error
        }
    }

    /// Finds a login code: a 4 to 8 digit number in a text that talks about a code.
    nonisolated static func loginCode(in text: String) -> String? {
        let all = NSRange(text.startIndex..., in: text)
        func ranges(_ pattern: String) -> [NSRange] {
            (try? NSRegularExpression(pattern: pattern, options: .caseInsensitive))?
                .matches(in: text, range: all).map(\.range) ?? []
        }
        let words = ranges(#"\b(otp|code|passcode|password|pin|verification)\b"#)
        // Skips amounts, longer numbers, and masked ones such as XX1234.
        let numbers = ranges(#"(?<![\d.,₹$€£*xX])(?<!inr )(?<!rs )[0-9]{4,8}(?![.,]?\d)"#)
        let nearest = numbers.min { a, b in
            func distance(_ range: NSRange) -> Int { words.map { abs($0.location - range.location) }.min() ?? 0 }
            return distance(a) < distance(b)
        }
        guard !words.isEmpty, let nearest, let range = Range(nearest, in: text) else { return nil }
        return String(text[range])
    }
}

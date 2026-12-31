import Foundation
import Observation

/// Replies being typed in the window. Kept in memory only, so they survive a look at another page,
/// a closed window, and a notification that goes away.
@MainActor @Observable
final class Replies {
    private struct Draft {
        var item: PhoneNotification
        var text = ""
        var isSending = false
        var problem: String?
    }

    private var drafts: [String: Draft] = [:]
    @ObservationIgnored private let companion: Companion

    init(companion: Companion) { self.companion = companion }

    func text(for item: PhoneNotification) -> String { drafts[item.chat]?.text ?? "" }
    func isSending(_ item: PhoneNotification) -> Bool { drafts[item.chat]?.isSending == true }
    func problem(with item: PhoneNotification) -> String? { drafts[item.chat]?.problem }

    func setText(_ text: String, for item: PhoneNotification) {
        guard text != self.text(for: item) else { return }
        drafts[item.chat, default: Draft(item: item)].text = text
        tidy(item.chat)
    }

    func discard(_ item: PhoneNotification) { drafts[item.chat] = nil }

    /// Notifications that are gone, but that you had typed a reply to.
    func unsent(besides current: [PhoneNotification]) -> [PhoneNotification] {
        let chats = Set(current.map(\.chat))
        return drafts.values.filter { !chats.contains($0.item.chat) }.map(\.item).sorted { $0.chat < $1.chat }
    }

    /// Sends once. The text stays if that failed.
    func send(to item: PhoneNotification) {
        let chat = item.chat, text = text(for: item)
        guard !isSending(item), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        drafts[chat]?.isSending = true
        drafts[chat]?.problem = nil
        Task {
            let problem = await companion.reply(text, key: item.key, conversation: item.conversation)
            drafts[chat]?.isSending = false
            drafts[chat]?.problem = problem
            if problem == nil && drafts[chat]?.text == text { drafts[chat]?.text = "" }
            tidy(chat)
        }
    }

    private func tidy(_ chat: String) {
        if let draft = drafts[chat], draft.text.isEmpty, !draft.isSending { drafts[chat] = nil }
    }
}

extension PhoneNotification {
    /// Who a reply would go to. Apps can reuse a notification for another chat, and not all of them
    /// say which chat it is, so then the title counts too.
    var chat: String { [key, conversation, conversation.isEmpty ? title : ""].joined(separator: "\u{0}") }
}

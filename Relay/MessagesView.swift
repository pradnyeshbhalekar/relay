import SwiftUI

/// Recent texts on the left, and the open conversation next to them.
struct MessagesView: View {
    let texts: TextMonitor
    let monitor: PhoneMonitor

    var body: some View {
        Group {
            if texts.chats.isEmpty && texts.target == nil { empty } else { chats }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar {
            Button { texts.reload() } label: { Label("Reload texts", systemImage: "arrow.clockwise") }
                .help("Reload texts from the phone")
                .disabled(texts.companion.state != .connected)
        }
        .onAppear { texts.viewers += 1 }
        .onDisappear { texts.viewers -= 1 }
    }

    private var chats: some View {
        HStack(spacing: 0) {
            ChatList(texts: texts, monitor: monitor).frame(width: 260)
            Divider()
            Group {
                if let target = texts.target {
                    // A new one for each person, so it starts at the newest text.
                    Conversation(texts: texts, monitor: monitor, target: target).id(target.id)
                } else {
                    ContentUnavailableView(
                        "Choose a conversation", systemImage: "message",
                        description: Text("To text someone else, pick them in Calls and click Text."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var empty: some View {
        if texts.companion.state != .connected {
            ContentUnavailableView(
                "Phone not connected", systemImage: "message", description: Text("Your texts show up here once it is."))
        } else if let error = texts.loadError {
            ContentUnavailableView("No texts to show", systemImage: "message", description: Text(error.message))
        } else if texts.hasLoaded {
            ContentUnavailableView(
                "No texts", systemImage: "message",
                description: Text("To text someone, pick them in Calls and click Text."))
        } else {
            ProgressView("Loading texts…").controlSize(.small)
        }
    }
}

extension PhoneMonitor {
    /// Contact names where known, otherwise the numbers.
    fileprivate func names(of numbers: [String]) -> String {
        numbers.map { PhoneNumber.contactName(for: PhoneNumber.tidyNumber($0), in: contacts) ?? $0 }
            .joined(separator: ", ")
    }
}

private struct ChatList: View {
    let texts: TextMonitor
    let monitor: PhoneMonitor

    var body: some View {
        List(selection: Binding(get: { texts.openChat?.id }, set: open)) {
            ForEach(texts.chats) { ChatRow(chat: $0, name: monitor.names(of: $0.numbers)) }
        }
        .safeAreaInset(edge: .bottom) {
            // Old texts stay in the list when loading new ones fails.
            if let error = texts.loadError, !texts.chats.isEmpty {
                ErrorText(error.message).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.bar)
            }
        }
    }

    private func open(_ id: String?) {
        guard let chat = texts.chats.first(where: { $0.id == id }), chat.id != texts.openChat?.id else { return }
        texts.target = .init(numbers: chat.numbers)
    }
}

private struct ChatRow: View {
    let chat: TextChat
    let name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).fontWeight(.medium).lineLimit(1)
                Spacer(minLength: 4)
                if let last = chat.messages.last {
                    Text(last.sentAt.shortText).font(.caption).foregroundStyle(.secondary).layoutPriority(1)
                }
            }
            if let last = chat.messages.last {
                Text((last.hasFailed ? "Not sent: " : last.isMine ? "You: " : "") + last.text)
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

private struct Conversation: View {
    let texts: TextMonitor
    let monitor: PhoneMonitor
    let target: TextMonitor.Target

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            let messages = texts.openMessages
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        let previous = index > 0 ? messages[index - 1] : nil
                        let next = index + 1 < messages.count ? messages[index + 1] : nil
                        if previous.map({ !Calendar.current.isDate($0.sentAt, inSameDayAs: message.sentAt) }) ?? true {
                            Text(day(of: message.sentAt)).font(.caption).foregroundStyle(.secondary)
                                .padding(.top, 12).padding(.bottom, 4)
                        }
                        Bubble(message: message, showsTime: !message.isClose(to: next))
                    }
                }
                .padding(16)
            }
            .defaultScrollAnchor(.bottom)
            .overlay {
                if messages.isEmpty {
                    Text("No recent texts. Older ones are on the phone.").foregroundStyle(.secondary)
                }
            }
            Divider()
            footer.padding(.horizontal, 16).padding(.vertical, 12)
        }
    }

    private var header: some View {
        let name = monitor.names(of: target.numbers)
        return HStack(alignment: .firstTextBaseline) {
            Text(name).font(.headline).lineLimit(1).help(name)
            Spacer()
            if let number = target.number, number != name {
                Text(number).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
    }

    @ViewBuilder private var footer: some View {
        if target.number == nil {
            Text(target.numbers.count > 1 ? "Reply to group chats on the phone." : "This sender can't receive replies.")
                .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        } else {
            Composer(texts: texts)
        }
    }

    private func day(of date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

extension TextChat.Message {
    /// One time under several quick texts is enough.
    fileprivate func isClose(to next: Self?) -> Bool {
        guard let next, !hasFailed else { return false }
        return next.isMine == isMine && next.date - date < 300_000 && Calendar.current.isDate(sentAt, inSameDayAs: next.sentAt)
    }
}

private struct Bubble: View {
    let message: TextChat.Message
    let showsTime: Bool

    var body: some View {
        VStack(alignment: message.isMine ? .trailing : .leading, spacing: 3) {
            Text(message.text)
                .textSelection(.enabled)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(message.isMine ? Color.white : .primary)
                .background(message.isMine ? Color.brand : .primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 15))
                .accessibilityLabel((message.isMine ? "You: " : "") + message.text)
            if !message.isMine, let code = TextMonitor.loginCode(in: message.text) {
                Button("Copy code \(code)") { NotificationMonitor.copy(code) }.controlSize(.small)
            }
            if message.hasFailed {
                Label("Not sent", systemImage: "exclamationmark.circle.fill").font(.caption).foregroundStyle(.red)
            } else if showsTime {
                Text(message.sentAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
        }
        .frame(maxWidth: 460, alignment: message.isMine ? .trailing : .leading)
        .frame(maxWidth: .infinity, alignment: message.isMine ? .trailing : .leading)
        .padding(message.isMine ? .leading : .trailing, 40)
        .padding(.bottom, showsTime ? 6 : 0)
    }
}

/// On its own, so typing doesn't redraw every conversation.
private struct Composer: View {
    @Bindable var texts: TextMonitor
    @FocusState private var isTyping: Bool

    private var isConnected: Bool { texts.companion.state == .connected }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let error = texts.sendError { ErrorText(error.message) }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Text message", text: $texts.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...5)
                    .focused($isTyping)
                    .onSubmit(send)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(.primary.opacity(0.2)) }
                Button(action: send) {
                    Group {
                        if texts.isSending {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.up.circle.fill").font(.system(size: 26)).foregroundStyle(Color.brand)
                                .opacity(texts.canSend ? 1 : 0.35)
                        }
                    }
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!texts.canSend)
                .help("Send")
                .accessibilityLabel(texts.isSending ? "Sending" : "Send")
            }
            Text(isConnected
                ? "Sends as SMS from your phone's number. Your carrier may charge for it."
                : "The phone isn't connected. You can send this once it is.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .task {
            guard texts.wantsTyping else { return }
            texts.wantsTyping = false
            // Not right away, because the list next to it takes the keyboard as it appears.
            try? await Task.sleep(for: .milliseconds(50))
            isTyping = true
        }
    }

    private func send() {
        Task { await texts.send() }
    }
}

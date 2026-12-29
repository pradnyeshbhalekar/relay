import AppKit
import SwiftUI

/// The Messages tab: recent texts, and one open conversation at a time.
struct MessagesView: View {
    @Bindable var texts: TextMonitor
    let monitor: PhoneMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let target = texts.target {
                conversation(with: target)
            } else {
                chatList
            }
            if let error = texts.sendError ?? texts.loadError {
                Text(error.message)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(height: 380, alignment: .top)
        .onAppear { texts.isTabOpen = true }
        .onDisappear { texts.isTabOpen = false }
    }

    private var chatList: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if let icon = AppStyle.image(for: "com.google.android.apps.messaging") {
                    Image(nsImage: icon).resizable().frame(width: 20, height: 20).accessibilityHidden(true)
                }
                Text("Messages").font(.headline)
                Spacer()
                Button { texts.reload() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Reload texts from the phone")
                    .accessibilityLabel("Reload texts")
                    .disabled(texts.companion.state != .connected)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(texts.chats) { chat in
                        Button { texts.target = .init(numbers: chat.numbers) } label: { row(for: chat) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .overlay {
                if texts.chats.isEmpty && texts.loadError == nil {
                    Text(emptyText).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
        }
    }

    private var emptyText: String {
        if texts.companion.state != .connected { return "Texts need the Relay app on the phone.\nPair it in the Phone tab." }
        return texts.hasLoaded ? "No texts" : "Loading…"
    }

    private func row(for chat: TextChat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(name(of: chat.numbers)).fontWeight(.medium).lineLimit(1)
                Spacer()
                if let last = chat.messages.last {
                    Text(time(last.sentAt)).font(.caption).foregroundStyle(.secondary)
                }
            }
            if let last = chat.messages.last {
                Text((last.isMine ? "You: " : "") + last.text)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }

    private func conversation(with target: TextMonitor.Target) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { texts.target = nil } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Back to messages")
                Text(name(of: target.numbers)).font(.headline).lineLimit(1)
            }
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(texts.openMessages) { bubble(for: $0) }
                }
            }
            .defaultScrollAnchor(.bottom)
            .overlay {
                if texts.openMessages.isEmpty {
                    Text("No recent texts. Older ones are on the phone.").foregroundStyle(.secondary)
                }
            }
            if target.number == nil {
                Text(target.numbers.count > 1
                    ? "Reply to group chats on the phone." : "This sender can't receive replies.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .bottom) {
                    TextField("Text message", text: $texts.draft, axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(send)
                    Button(texts.isSending ? "Sending…" : "Send", action: send).disabled(!texts.canSend)
                }
                Text("Sends as SMS from your phone's number. Your carrier may charge for it.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func bubble(for message: TextChat.Message) -> some View {
        VStack(alignment: message.isMine ? .trailing : .leading, spacing: 2) {
            Text(message.text)
                .textSelection(.enabled)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .foregroundStyle(message.isMine ? Color.white : .primary)
                .background(
                    message.isMine ? AnyShapeStyle(.blue) : AnyShapeStyle(.quaternary),
                    in: RoundedRectangle(cornerRadius: 12))
            if !message.isMine, let code = TextMonitor.loginCode(in: message.text) {
                Button("Copy code \(code)") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                }
                .controlSize(.small)
            }
            Text(message.hasFailed ? "Not sent" : time(message.sentAt))
                .font(.caption2)
                .foregroundStyle(message.hasFailed ? Color.red : .secondary)
        }
        .frame(maxWidth: .infinity, alignment: message.isMine ? .trailing : .leading)
        .padding(message.isMine ? .leading : .trailing, 40)
    }

    private func send() {
        Task { await texts.send() }
    }

    private func name(of numbers: [String]) -> String {
        numbers.map { ADBClient.contactName(for: ADBClient.tidyNumber($0), in: monitor.contacts) ?? $0 }
            .joined(separator: ", ")
    }

    private func time(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.day().month(.abbreviated))
    }
}

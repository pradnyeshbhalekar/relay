import SwiftUI

struct NotificationsPage: View {
    let notifications: NotificationMonitor

    private var isConnected: Bool { notifications.companion.state == .connected }

    var body: some View {
        let unsent = notifications.replies.unsent(besides: notifications.current)
        if notifications.current.isEmpty && unsent.isEmpty {
            ContentUnavailableView(
                isConnected ? "Nothing new" : "Phone not connected", systemImage: isConnected ? "bell" : "bell.slash",
                description: Text(isConnected
                    ? "Notifications on your phone show up here. Choose the apps in Settings."
                    : "Notifications on your phone show up here once it is."))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !isConnected {
                        Text("The phone isn't connected, so these may be out of date.").foregroundStyle(.secondary)
                    }
                    ForEach(unsent, id: \.chat) { item in
                        UnsentReply(item: item, replies: notifications.replies)
                        Divider()
                    }
                    ForEach(notifications.current, id: \.chat) { item in
                        NotificationRow(item: item, replies: notifications.replies, isConnected: isConnected)
                        if item != notifications.current.last { Divider() }
                    }
                }
                .padding(24)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

extension PhoneNotification {
    var time: Date? {
        guard let when = Double(when), when > 0 else { return nil }
        return Date(timeIntervalSince1970: when / 1000)
    }
}

/// Who, which app, when, and the text.
private struct NotificationSummary: View {
    let item: PhoneNotification

    private var details: String {
        // Without a title, the app's name is already the title.
        [item.title.isEmpty ? nil : AppStyle.name(of: item.app), item.time?.shortText].compactMap(\.self).joined(separator: ", ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let picture = item.picture.flatMap(AppStyle.picture) {
                Image(nsImage: picture).resizable().interpolation(.high)
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(alignment: .bottomTrailing) { AppIcon(app: item.app, size: 15).offset(x: 4, y: 4) }
                    .accessibilityHidden(true)
            } else {
                AppIcon(app: item.app)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title.isEmpty ? AppStyle.name(of: item.app) : item.title).fontWeight(.semibold).lineLimit(1)
                    Spacer(minLength: 12)
                    Text(details).font(.caption).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
                }
                if !item.text.isEmpty {
                    Text(item.text).foregroundStyle(.secondary).lineLimit(6).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct NotificationRow: View {
    let item: PhoneNotification
    let replies: Replies
    let isConnected: Bool
    @State private var isReplying = false
    @FocusState private var isTyping: Bool

    private var isSending: Bool { replies.isSending(item) }
    private var canSend: Bool {
        isConnected && !isSending && !replies.text(for: item).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NotificationSummary(item: item)
            let code = item.loginCode
            if code != nil || item.canReply {
                VStack(alignment: .leading, spacing: 8) {
                    if let code { Button("Copy code \(code)") { NotificationMonitor.copy(code) } }
                    if item.canReply { reply }
                }
                // In line with the text above.
                .padding(.leading, 44)
            }
        }
    }

    @ViewBuilder private var reply: some View {
        if isReplying || isSending || !replies.text(for: item).isEmpty {
            HStack {
                TextField("Reply", text: Binding(get: { replies.text(for: item) }, set: { replies.setText($0, for: item) }))
                    .textFieldStyle(.roundedBorder)
                    .focused($isTyping)
                    .onSubmit(send)
                    .onExitCommand { isReplying = false }
                    .accessibilityLabel("Reply to \(item.title)")
                Button(isSending ? "Sending…" : "Send", action: send).disabled(!canSend)
            }
            .onAppear {
                isTyping = isReplying
                // So the field stays when you delete an old draft to start again.
                isReplying = true
            }
        } else {
            Button("Reply") { isReplying = true }.disabled(!isConnected)
        }
        if let problem = replies.problem(with: item) { ErrorText(problem) }
    }

    private func send() {
        guard canSend else { return }
        replies.send(to: item)
        // Closes the field once it's sent. If that fails, the text keeps it open.
        isReplying = false
    }
}

/// Keeps what you typed when its notification goes away.
private struct UnsentReply: View {
    let item: PhoneNotification
    let replies: Replies

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NotificationSummary(item: item)
            VStack(alignment: .leading, spacing: 8) { reply }.padding(.leading, 44)
        }
    }

    @ViewBuilder private var reply: some View {
        Text(replies.text(for: item)).textSelection(.enabled)
        if replies.isSending(item) {
            Text("Sending…").foregroundStyle(.secondary)
        } else {
            Text(replies.problem(with: item) ?? "Not sent. This notification is no longer on the phone.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Copy reply") { NotificationMonitor.copy(replies.text(for: item)) }
                Button("Discard") { replies.discard(item) }
            }
        }
    }
}

/// One app notification on the phone. Kept in memory only, never logged.
struct PhoneNotification: Equatable, Sendable {
    let app, key, title, text, when, conversation: String
    let canReply: Bool
    /// The phone decides this. It leaves out silent, ongoing and summary notifications, and any that
    /// Do Not Disturb holds back.
    let shouldAlert: Bool

    var isWorthShowing: Bool { shouldAlert && !(title.isEmpty && text.isEmpty) }
}

struct NotificationSnapshot: Sendable {
    /// Every app with a notification right now, chosen or not.
    let apps: Set<String>
    /// Notifications from the chosen apps only.
    let notifications: [PhoneNotification]
}

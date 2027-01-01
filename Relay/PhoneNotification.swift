/// One app notification on the phone. Kept in memory only, never logged.
struct PhoneNotification: Equatable, Sendable {
    let app, key, title, text, when, conversation: String
    let canReply: Bool
    /// The phone decides this. It leaves out silent, ongoing and summary notifications, and any that
    /// Do Not Disturb holds back.
    let shouldAlert: Bool
    /// The expanded text, if it says more.
    var longText = ""
    /// Android replaced the text because it has a login code.
    var isHidden = false
    /// Which picture of the sender goes with it, if any.
    var picture: String?

    /// Checks the title last, because it's usually just a name.
    var loginCode: String? {
        guard !isHidden else { return nil }
        return [text, longText, title + "\n" + text].lazy.compactMap(TextMonitor.loginCode).first
    }

    var isWorthShowing: Bool { shouldAlert && !(title.isEmpty && text.isEmpty) }
}

struct NotificationSnapshot: Sendable {
    /// Every app with a notification right now, chosen or not.
    let apps: Set<String>
    /// Notifications from the chosen apps only.
    let notifications: [PhoneNotification]
    /// Whether an empty list really means there are none. Older phone apps can't tell.
    var isCertain = false
}

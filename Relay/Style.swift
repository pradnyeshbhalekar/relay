import SwiftUI

extension Color {
    /// Relay's blue, #2F6BFF.
    static let brand = Color(red: 47 / 255, green: 107 / 255, blue: 1)
}

struct AppIcon: View {
    let app: String
    var size: CGFloat = 32

    var body: some View {
        if let icon = AppStyle.image(for: app) {
            Image(nsImage: icon).resizable().interpolation(.high)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}

struct ErrorText: View {
    let message: String
    init(_ message: String) { self.message = message }

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.callout)
            .foregroundStyle(.red)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension Date {
    /// The time today, and the day before that.
    var shortText: String {
        Calendar.current.isDateInToday(self)
            ? formatted(date: .omitted, time: .shortened)
            : formatted(.dateTime.day().month(.abbreviated))
    }
}

extension Companion {
    var statusText: String {
        switch state {
        case .connected: isAway ? "Connected, away" : "Connected"
        case .searching: "Looking for phone…"
        case .notPaired: "Not paired"
        }
    }
}

extension RelayError {
    /// These only make sense next to the buttons that send things.
    var isAboutSending: Bool {
        [.notAWebLink, .nothingToCopy, .clipboardTooLong, .alertsNotAllowed].contains(self)
    }

    /// And these only next to the dialer or a call.
    var isAboutCalls: Bool {
        [.invalidNumber, .notRinging, .notOnCall, .alreadyOnCall, .callsNotAllowed, .audioNotChanged, .holdNotChanged]
            .contains(self)
    }
}

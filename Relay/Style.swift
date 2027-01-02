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

/// A person's initials, or a symbol when there's only a number.
struct Avatar: View {
    let name: String
    let size: CGFloat

    private var initials: String {
        guard name != "Unknown caller" else { return "" }
        return name.split(separator: " ").prefix(2)
            .compactMap(\.first).filter(\.isLetter).map { $0.uppercased() }.joined()
    }

    var body: some View {
        Circle().fill(Color.brand.gradient).frame(width: size, height: size).overlay {
            if initials.isEmpty {
                Image(systemName: "person.fill").font(.system(size: size * 0.42))
            } else {
                Text(initials).font(.system(size: size * 0.38, weight: .bold))
            }
        }
        .foregroundStyle(.white)
        .accessibilityHidden(true)
    }
}

/// What's behind the window, blurred. macOS makes it solid if Reduce transparency is on.
struct FrostedGlass: NSViewRepresentable {
    static let savedKey = "blursBackground"

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = Glass()
        // The one that's easiest to read on.
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}

    private final class Glass: NSVisualEffectView {
        /// The bar at the top would otherwise stay solid on pages that don't scroll.
        override func viewWillMove(toWindow new: NSWindow?) {
            super.viewWillMove(toWindow: new)
            window?.titlebarAppearsTransparent = false
            new?.titlebarAppearsTransparent = true
        }
    }
}

struct FadingButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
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
        case .searching: isBlocked ? "Local network blocked" : "Looking for phone…"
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

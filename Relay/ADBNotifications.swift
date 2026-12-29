import Foundation

/// One app notification on the phone. Kept in memory only, never logged.
struct PhoneNotification: Equatable, Sendable {
    var app = ""
    var key = ""
    var title = ""
    var text = ""
    var when = ""
    var flags = ""
    var importance = ""
    var isSilenced = false
    /// Only the companion app fills these in, because adb can't reply.
    var conversation = ""
    var canReply = false

    /// Skips silent, ongoing and group summary notifications, and any that Do Not Disturb holds back.
    var isWorthShowing: Bool {
        let skipped = ["ONGOING_EVENT", "GROUP_SUMMARY", "FOREGROUND_SERVICE"]
        return ["DEFAULT", "HIGH", "MAX"].contains(importance) && !isSilenced
            && !skipped.contains(where: flags.contains) && !(title.isEmpty && text.isEmpty)
    }
}

struct NotificationSnapshot: Sendable {
    /// Every app with a notification right now, chosen or not.
    var apps: Set<String> = []
    /// Notifications from the chosen apps only.
    var notifications: [PhoneNotification] = []
}

extension ADBClient {
    func notifications(from apps: Set<String>) async throws -> NotificationSnapshot {
        let device = try await connectedDevice()
        let output = try await shell(Self.notificationCommand(for: apps), on: device)
        return Self.parseNotifications(output)
    }

    static func isValidPackage(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.allSatisfy {
            ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122)
                || $0 == 46 || $0 == 95
        }
    }

    /// The full report is about 1 MB, so the phone cuts it down to the chosen apps and a few fields.
    static func notificationCommand(for apps: Set<String>) -> String {
        // Checked because the phone's shell will parse these names.
        let chosen = apps.filter(isValidPackage).sorted().joined(separator: " ")
        // Indentation tells fields apart from message text, which can contain line breaks.
        let filter = #"""
            BEGIN { n = split(chosen, list, " "); for (i = 1; i <= n; i++) want[list[i]] = 1 }
            /^  Notification List:/ { inside = 1; next }
            /^  [A-Z]/ { inside = 0 }
            !inside { next }
            /^    NotificationRecord\(/ {
                pkg = $0; sub(/^.*NotificationRecord\([^ ]* pkg=/, "", pkg); sub(/ .*/, "", pkg)
                print "@app " pkg; on = (pkg in want); public = 0; more = 0
                if (on) print "@begin " pkg
                next
            }
            !on { next }
            /^      publicNotification=/ { public = 1; more = 0; next }
            /^      stats=/ { public = 0; more = 0; next }
            public { next }
            /^      (key|flags|mImportance|mIntercept)=/ { print "@" substr($0, 7); more = 1; next }
            /^            when=/ { print "@" substr($0, 13); more = 0; next }
            /^                android\.(title|text)=/ { print "@" substr($0, 17); more = 1; next }
            /^      [^ ]/ || /^            [^ ]/ || /^                [^ ]/ { more = 0; next }
            more { print " " $0 }
            """#
        return "dumpsys notification --noredact | awk -v chosen='\(chosen)' '\(filter)'"
    }

    static func parseNotifications(_ output: String) -> NotificationSnapshot {
        var snapshot = NotificationSnapshot()
        var fields: [String: String] = [:]
        var lastField: String?

        func finish() {
            guard let app = fields["app"] else { return }
            snapshot.notifications.append(PhoneNotification(
                app: app, key: fields["key"] ?? "",
                title: unwrap(fields["android.title"]), text: unwrap(fields["android.text"]),
                when: fields["when"] ?? "", flags: fields["flags"] ?? "",
                importance: fields["mImportance"] ?? "", isSilenced: fields["mIntercept"] == "true"))
        }

        for line in output.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("@app ") {
                snapshot.apps.insert(String(line.dropFirst(5)))
            } else if line.hasPrefix("@begin ") {
                finish()
                fields = ["app": String(line.dropFirst(7))]
                lastField = nil
            } else if line.hasPrefix("@"), let equals = line.firstIndex(of: "=") {
                let name = String(line[line.index(after: line.startIndex)..<equals])
                fields[name] = String(line[line.index(after: equals)...])
                lastField = name
            } else if line.hasPrefix(" "), let lastField {
                // The rest of a value that contains line breaks.
                fields[lastField, default: ""] += "\n" + line.dropFirst()
            }
        }
        finish()
        return snapshot
    }

    /// Turns `String (Hello)` into `Hello`.
    private static func unwrap(_ value: String?) -> String {
        guard let value, let open = value.range(of: " ("), value.hasSuffix(")") else { return "" }
        return String(value[open.upperBound...].dropLast())
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

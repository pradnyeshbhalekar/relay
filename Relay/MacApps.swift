import AppKit

/// Finds out whether a phone app is also open on this Mac, where it shows its own notifications.
@MainActor
enum MacApps {
    static let savedKey = "skipsOpenApps"
    static var isOn: Bool { UserDefaults.standard.object(forKey: savedKey) as? Bool ?? true }

    /// Apps with another name on the Mac.
    private static let macNames = [
        "com.microsoft.office.outlook": "Microsoft Outlook",
        "com.microsoft.teams": "Microsoft Teams",
        "org.telegram.messenger": "Telegram",
        "us.zoom.videomeetings": "zoom.us",
    ]

    static func isOpen(_ app: String) -> Bool {
        let names = Set([AppStyle.name(of: app), macNames[app]].compactMap { $0 }.map(plain))
        return NSWorkspace.shared.runningApplications.contains {
            $0.activationPolicy != .prohibited && !$0.isTerminated
                && matches(names, name: $0.localizedName, id: $0.bundleIdentifier, path: $0.bundleURL?.path)
        }
    }

    static func matches(_ names: Set<String>, name: String?, id: String?, path: String?) -> Bool {
        guard let name = name.map(plain), !name.isEmpty, let id else { return false }
        // Apple's Messages, Calendar and Photos aren't Google's, but web apps added with Safari count.
        if id.hasPrefix("com.apple."), !id.hasPrefix("com.apple.Safari.WebApp") { return false }
        // Helpers inside an app can outlive it.
        if let path, path.components(separatedBy: ".app/").count > 1 { return false }
        return names.contains(name)
    }

    /// WhatsApp's name on the Mac starts with an invisible character.
    static func plain(_ name: String) -> String {
        String(name.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains))
    }
}

import ServiceManagement
import SwiftUI

struct OpenAtLoginToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var failed = false

    // macOS remembers where the app is, so the build folder would be a bad place to start it from.
    private let isInstalled = ["/Applications/", NSHomeDirectory() + "/Applications/"]
        .contains { Bundle.main.bundlePath.hasPrefix($0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Open at login", isOn: Binding(
                get: { status == .enabled || status == .requiresApproval }, set: update))
                .disabled(!isInstalled)
            if let hint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if status == .requiresApproval {
                Button("Open Login Items settings") { SMAppService.openSystemSettingsLoginItems() }
                    .controlSize(.small)
            }
        }
        // Picks up changes made in System Settings when you come back.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
    }

    private var hint: String? {
        if !isInstalled { return "Move Relay to Applications to use this." }
        if status == .requiresApproval { return "Turn Relay on in System Settings to finish." }
        if failed { return "macOS didn't allow that. Add Relay in System Settings > General > Login Items." }
        return nil
    }

    private func update(_ isOn: Bool) {
        do {
            if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            failed = false
        } catch {
            failed = true
        }
        status = SMAppService.mainApp.status
    }
}

import AVFoundation
import SwiftUI

/// The window and ringtone shown while the phone rings.
@MainActor
final class IncomingCallWindow {
    private let monitor: PhoneMonitor
    private var panel: NSPanel?
    private var player: AVAudioPlayer?

    init(monitor: PhoneMonitor) {
        self.monitor = monitor
    }

    func show() {
        close()
        let view = IncomingCallView(
            monitor: monitor,
            stopRingtone: { [weak self] in self?.stopRingtone() },
            dismiss: { [weak self] in self?.close() })
        let content = ClickThroughHostingView(rootView: view)
        content.setFrameSize(content.fittingSize)

        // Non-activating, so it doesn't take the keyboard away from what you're typing in.
        let panel = NSPanel(
            contentRect: content.frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.contentView = content
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(
                NSPoint(x: screen.maxX - content.frame.width - 16, y: screen.maxY - 16))
        }
        panel.orderFrontRegardless()
        self.panel = panel
        // A ringtone would be heard by the person you're already talking to.
        if !monitor.isSecondCall { startRingtone() }
    }

    func close() {
        stopRingtone()
        panel?.close()
        panel = nil
    }

    private func startRingtone() {
        // The first one is the iPhone's ringtone, which comes with macOS.
        // The second is a standard alert sound, in case Apple ever moves the first.
        let paths = [
            "/System/Library/PrivateFrameworks/ToneLibrary.framework/Versions/A/Resources/Ringtones/Reflection.m4r",
            "/System/Library/Sounds/Submarine.aiff",
        ]
        player = paths.lazy
            .compactMap { try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: $0)) }.first
        player?.numberOfLoops = -1
        player?.play()
    }

    private func stopRingtone() {
        player?.stop()
        player = nil
    }
}

/// Lets the first click press a button, even while another app is in front.
private final class ClickThroughHostingView: NSHostingView<IncomingCallView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct IncomingCallView: View {
    let monitor: PhoneMonitor
    let stopRingtone: () -> Void
    let dismiss: () -> Void

    private var initials: String {
        (monitor.caller ?? "").split(separator: " ").prefix(2)
            .compactMap(\.first).filter(\.isLetter).map { $0.uppercased() }.joined()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                avatar
                VStack(alignment: .leading, spacing: 2) {
                    Text(monitor.caller ?? "Unknown caller").font(.title3.bold()).lineLimit(1)
                    Text(monitor.actionError?.message ?? (monitor.isSecondCall ? "Second call" : "Pixel call"))
                        .foregroundStyle(monitor.actionError == nil ? Color.secondary : .red)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Button(action: dismiss) { Image(systemName: "xmark.circle.fill").font(.title3) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Silence on this Mac. The phone keeps ringing.")
                    .accessibilityLabel("Silence and hide")
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .frame(height: 56)

            HStack(spacing: 10) {
                if monitor.canDecline {
                    callButton("Decline", "phone.down.fill", .red) { monitor.decline() }
                } else {
                    // With adb, declining could end the current call, so this only hides the window.
                    callButton("Ignore", "bell.slash.fill", .gray, action: dismiss)
                }
                callButton("Accept", "phone.fill", .green) { monitor.answer() }
            }
            .disabled(monitor.isBusy)
        }
        .padding(16)
        .frame(width: 340)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private var avatar: some View {
        Circle().fill(.blue.gradient).frame(width: 56, height: 56).overlay {
            if initials.isEmpty {
                Image(systemName: "person.fill").font(.title)
            } else {
                Text(initials).font(.title2.bold())
            }
        }
        .foregroundStyle(.white)
        .accessibilityHidden(true)
    }

    private func callButton(
        _ title: String, _ symbol: String, _ color: Color, action: @escaping () -> Void
    ) -> some View {
        Button {
            stopRingtone()
            action()
        } label: {
            Label(title, systemImage: symbol)
                .font(.body.bold())
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(color.opacity(monitor.isBusy ? 0.5 : 1), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

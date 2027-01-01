import AVFoundation
import Observation
import SwiftUI

/// The window for a call, from the first ring to hanging up, and the ringtone.
@MainActor
final class CallWindow {
    private let monitor: PhoneMonitor
    private let ending = CallEnding()
    private var panel: NSPanel?
    private var player: AVAudioPlayer?
    private var closing: Task<Void, Never>?
    private var keepingOnScreen: Task<Void, Never>?

    init(monitor: PhoneMonitor) {
        self.monitor = monitor
    }

    var isOpen: Bool { panel != nil }

    func callChanged(from previous: CallState, to state: CallState) {
        if state != .ringing { stopRingtone() }
        switch state {
        case .ringing:
            show()
            // A ringtone would be heard by the person you're already talking to.
            if !monitor.isSecondCall { startRingtone() }
        case .calling:
            // Calls you start on the phone don't need a window here. The menu can still open it.
            if monitor.dialedHere { show() }
        case .onCall:
            // Otherwise it stays open if you accepted here, and stays hidden if you closed it.
            if previous == .idle && monitor.dialedHere { show() }
        case .idle where previous == .onCall || previous == .calling:
            guard isOpen else { return }
            ending.message = previous == .calling ? "Not answered" : "Call ended"
            closing = Task {
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { close() }
            }
        case .idle, .unknown:
            close()
        }
    }

    func show() {
        close()
        let content = ClickThroughHostingView(rootView: CallView(
            monitor: monitor, ending: ending,
            stopRingtone: { [weak self] in self?.stopRingtone() },
            dismiss: { [weak self] in self?.close() },
            resize: { [weak self] in self?.resize(to: $0) }))
        content.sizingOptions = []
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
        keepOnScreen()
    }

    func close() {
        closing?.cancel()
        closing = nil
        keepingOnScreen?.cancel()
        keepingOnScreen = nil
        ending.message = nil
        stopRingtone()
        panel?.close()
        panel = nil
    }

    /// Brings the window back if you drop it partly off the screen, or a display is disconnected.
    private func keepOnScreen() {
        keepingOnScreen = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
                guard let self, let panel, !Task.isCancelled else { return }
                // Not while it's being dragged.
                guard NSEvent.pressedMouseButtons == 0 else { continue }
                let frame = Self.onScreen(panel.frame, for: panel)
                if frame != panel.frame { panel.setFrame(frame, display: true, animate: true) }
            }
        }
    }

    private static func onScreen(_ frame: NSRect, for panel: NSPanel) -> NSRect {
        guard let area = (panel.screen ?? NSScreen.main)?.visibleFrame else { return frame }
        return move(frame, into: area)
    }

    /// If it can't all fit, the bottom stays visible, because that's where Hang up is.
    nonisolated static func move(_ frame: NSRect, into area: NSRect) -> NSRect {
        var frame = frame
        frame.origin.x = max(area.minX, min(frame.minX, area.maxX - frame.width))
        frame.origin.y = max(area.minY, min(frame.minY, area.maxY - frame.height))
        return frame
    }

    /// Grows downwards, so the window stays where you put it, unless that would leave the screen.
    private func resize(to size: CGSize) {
        guard let panel, size.height > 0, panel.frame.size != size else { return }
        let top = panel.frame.maxY
        let frame = NSRect(x: panel.frame.minX, y: top - size.height, width: size.width, height: size.height)
        panel.setFrame(Self.onScreen(frame, for: panel), display: true)
        panel.invalidateShadow()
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

/// What the window says for a moment after a call.
@MainActor @Observable
final class CallEnding {
    var message: String?
}

/// Lets the first click press a button, even while another app is in front.
private final class ClickThroughHostingView: NSHostingView<CallView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct CallView: View {
    let monitor: PhoneMonitor
    let ending: CallEnding
    let stopRingtone: () -> Void
    let dismiss: () -> Void
    let resize: (CGSize) -> Void
    @State var showsKeypad = false
    @State private var typed = ""
    /// The caller disappears from the monitor as soon as the call ends.
    @State private var lastCaller: String?

    private var isRinging: Bool { monitor.callState == .ringing }
    private var caller: String { monitor.caller ?? lastCaller ?? "Unknown caller" }

    var body: some View {
        VStack(spacing: 18) {
            header
            if ending.message == nil {
                if isRinging {
                    ringingButtons
                    talkHere(isOn: monitor.talksOnMac)
                } else {
                    if let other = monitor.otherCall { otherCall(other) }
                    if monitor.callState == .onCall && monitor.audio != nil {
                        controls
                        if !showsKeypad { macSoundButton }
                    }
                    if monitor.callState == .calling { talkHere(isOn: monitor.movesToMac) }
                    if showsKeypad && monitor.callState == .onCall { keypad }
                    roundButton("Hang up", "phone.down.fill", fill: .red, size: 60) { monitor.hangUp() }
                        .disabled(monitor.isBusy)
                }
            }
        }
        .padding(20)
        .frame(width: 320)
        .background(
            LinearGradient(colors: [Color(white: 0.2), Color(white: 0.09)], startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 26))
        .overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(.white.opacity(0.12)) }
        .overlay(alignment: .topTrailing) { hideButton }
        .environment(\.colorScheme, .dark)
        .fixedSize()
        .onGeometryChange(for: CGSize.self, of: \.size, action: resize)
        .onChange(of: monitor.caller, initial: true) { if let name = $1 { lastCaller = name } }
        .onChange(of: monitor.callState) { if $1 != .onCall { showsKeypad = false; typed = "" } }
    }

    // MARK: Who and how long

    private var header: some View {
        VStack(spacing: 6) {
            // Makes room for the keypad on small screens.
            if !showsKeypad { Avatar(name: caller, size: 72) }
            Text(caller).font(.title2.bold()).lineLimit(1).truncationMode(.middle)
            status.font(.callout).foregroundStyle(.secondary)
            if let error = monitor.sound.error ?? monitor.actionError, ending.message == nil {
                Text(error.message).font(.caption).foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var status: some View {
        if let message = ending.message {
            Text(message)
        } else if isRinging {
            Text(monitor.isSecondCall ? "Second call" : "Incoming call")
        } else if monitor.callState == .calling {
            Text("Calling…")
        } else if monitor.isOnHold {
            Text("On hold").foregroundStyle(.orange)
        } else if let start = monitor.callStart {
            Text(start, style: .timer).monospacedDigit()
        } else {
            Text("On a call")
        }
    }

    private var hideButton: some View {
        Button(action: dismiss) { Image(systemName: "xmark.circle.fill").font(.title3) }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(isRinging
                ? "Silence on this Mac. The phone keeps ringing."
                : "Hide this window. The call continues, and Relay's menu can show it again.")
            .accessibilityLabel(isRinging ? "Silence and hide" : "Hide")
            .padding(14)
    }

    // MARK: Buttons

    private var ringingButtons: some View {
        HStack(spacing: 64) {
            roundButton("Decline", "phone.down.fill", fill: .red, size: 60) { stopRingtone(); monitor.decline() }
            roundButton("Accept", "phone.fill", fill: .green, size: 60) { stopRingtone(); monitor.answer() }
        }
        .disabled(monitor.isBusy)
    }

    private var controls: some View {
        HStack(alignment: .top, spacing: 14) {
            if let audio = monitor.audio {
                toggle(audio.muted ? "Muted" : "Mute", "mic.slash.fill", isOn: audio.muted) {
                    monitor.setMuted(!audio.muted)
                }
                .disabled(monitor.isBusy)
                soundButton(audio).disabled(monitor.isBusy)
            }
            toggle("Keypad", "circle.grid.3x3.fill", isOn: showsKeypad) { showsKeypad.toggle() }
            toggle(monitor.isOnHold ? "Resume" : "Hold", monitor.isOnHold ? "play.fill" : "pause.fill",
                isOn: monitor.isOnHold) { monitor.setHold(!monitor.isOnHold) }
                .disabled(monitor.isBusy || !monitor.canHold)
        }
    }

    /// One click for the speaker. With headphones or a car connected, a list of places instead.
    @ViewBuilder private func soundButton(_ audio: CallAudio) -> some View {
        let outputs = audio.outputs ?? []
        if outputs.count > 2 {
            Menu {
                ForEach(outputs) { output in
                    Button { monitor.setOutput(output) } label: {
                        Label(output.name, systemImage: output.isCurrent ? "checkmark" : output.symbol)
                    }
                }
            } label: {
                buttonFace("Sound", outputs.first(where: \.isCurrent)?.symbol ?? "speaker.wave.3.fill",
                    fill: audio.speaker ? .white : .white.opacity(0.15), symbolColor: audio.speaker ? .black : .white)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .help("Choose where the phone plays the call")
        } else {
            toggle("Speaker", "speaker.wave.3.fill", isOn: audio.speaker) { monitor.setSpeaker(!audio.speaker) }
                .disabled(!audio.hasSpeaker)
                .help("Changes the sound on the phone")
        }
    }

    /// Before the call is picked up. After that, macSoundButton moves it.
    private func talkHere(isOn: Bool) -> some View {
        Button { monitor.setTalksOnMac(!isOn) } label: {
            Label("Talk on this Mac", systemImage: isOn ? "checkmark" : "laptopcomputer")
                .font(.callout.weight(.medium))
                .foregroundStyle(isOn ? .black : .white)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(isOn ? .white : .white.opacity(0.15), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(FadingButtonStyle())
        .disabled(!monitor.canTalkOnMac)
        .help("Uses this Mac's microphone and speakers as soon as the call is picked up")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var macSoundButton: some View {
        let sound = monitor.sound
        return Button { sound.state == .off ? sound.start() : sound.stop() } label: {
            Label(sound.state == .off ? "Move call to this Mac" : sound.state == .starting ? "Moving…" : "Move back to phone",
                systemImage: sound.state == .on ? "iphone" : "laptopcomputer")
                .font(.callout.weight(.medium))
                .foregroundStyle(sound.state == .on ? .black : .white)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(sound.state == .on ? .white : .white.opacity(0.15), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(FadingButtonStyle())
        .disabled(sound.state == .starting || monitor.isOnHold)
        .help("Talk through this Mac's microphone and speakers")
    }

    private var keypad: some View {
        VStack(spacing: 8) {
            Text(typed.isEmpty ? " " : typed).font(.title3.monospacedDigit()).lineLimit(1).truncationMode(.head)
            ForEach(["123", "456", "789", "*0#"], id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row.map(String.init), id: \.self) { key in
                        Button {
                            typed += key
                            monitor.sendTone(key)
                        } label: {
                            Text(key).font(.title2.weight(.medium))
                                .frame(width: 76, height: 40)
                                .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func otherCall(_ call: PhoneCall) -> some View {
        HStack {
            Image(systemName: "pause.circle.fill").foregroundStyle(.orange)
            Text(monitor.name(of: call)).lineLimit(1)
            Text("on hold").foregroundStyle(.secondary)
            Spacer()
            Button("Swap") { monitor.swap(to: call) }.disabled(monitor.isBusy)
        }
        .font(.callout)
        .padding(10)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private func toggle(
        _ title: String, _ symbol: String, isOn: Bool, action: @escaping () -> Void
    ) -> some View {
        roundButton(title, symbol, fill: isOn ? .white : .white.opacity(0.15),
            symbolColor: isOn ? .black : .white, size: 52, action: action)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func roundButton(
        _ title: String, _ symbol: String, fill: Color, symbolColor: Color = .white, size: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) { buttonFace(title, symbol, fill: fill, symbolColor: symbolColor, size: size) }
            .buttonStyle(FadingButtonStyle())
    }

    private func buttonFace(
        _ title: String, _ symbol: String, fill: Color, symbolColor: Color, size: CGFloat = 52
    ) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(symbolColor)
                .frame(width: size, height: size)
                .background(fill, in: Circle())
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
        }
        .frame(minWidth: 58)
        .contentShape(Rectangle())
    }
}

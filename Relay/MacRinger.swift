import AVFoundation
import Observation
import SwiftUI

/// Something that can make the "find my Mac" sound.
@MainActor
protocol RingPlayer: AnyObject {
    /// False if there's no sound to play.
    func play() -> Bool
    func stop()
}

/// Rings this Mac when the phone asks, until someone stops it or a minute has passed.
@MainActor @Observable
final class MacRinger {
    private(set) var isRinging = false
    /// In seconds.
    @ObservationIgnored var limit = 60.0
    @ObservationIgnored var onChange: (_ isRinging: Bool) -> Void = { _ in }
    @ObservationIgnored private let companion: Companion
    @ObservationIgnored private let monitor: PhoneMonitor
    @ObservationIgnored private let player: any RingPlayer
    @ObservationIgnored private var ending: Task<Void, Never>?

    init(companion: Companion, monitor: PhoneMonitor, player: (any RingPlayer)? = nil) {
        self.companion = companion
        self.monitor = monitor
        self.player = player ?? AlarmPlayer()
        companion.onRingMac = { [weak self] isOn in
            guard let self else { return .commandFailed }
            guard isOn else { stop(); return nil }
            return start()
        }
        companion.onDisconnected = { [weak self] in self?.stop() }
    }

    /// Returns nil if it's ringing, or the reason it isn't.
    private func start() -> RelayError? {
        // The other person would hear it, and it would hide the ringtone.
        guard !monitor.hasCall else { return .alreadyOnCall }
        guard !isRinging else { return nil }
        guard player.play() else { return .commandFailed }
        set(true)
        ending = Task {
            try? await Task.sleep(for: .seconds(limit))
            if !Task.isCancelled { stop() }
        }
        return nil
    }

    func stop() {
        guard isRinging else { return }
        ending?.cancel()
        ending = nil
        player.stop()
        set(false)
    }

    func callChanged() {
        if monitor.hasCall { stop() }
    }

    private func set(_ isOn: Bool) {
        isRinging = isOn
        companion.isMacRinging = isOn
        onChange(isOn)
    }
}

/// Plays at the Mac's own volume, which Relay leaves alone.
private final class AlarmPlayer: RingPlayer {
    private var player: AVAudioPlayer?

    func play() -> Bool {
        // The first comes with macOS. The second is a standard alert sound, in case Apple ever moves it.
        let paths = [
            "/System/Library/PrivateFrameworks/ToneLibrary.framework/Versions/A/Resources/Ringtones/Radar.m4r",
            "/System/Library/Sounds/Sosumi.aiff",
        ]
        player = paths.lazy.compactMap { try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: $0)) }.first
        player?.numberOfLoops = -1
        return player?.play() == true
    }

    func stop() {
        player?.stop()
        player = nil
    }
}

/// A window with a Stop button, above everything else while the Mac rings.
@MainActor
final class RingWindow {
    private var panel: NSPanel?

    func ringingChanged(_ isRinging: Bool, stop: @escaping () -> Void) {
        panel?.close()
        panel = nil
        guard isRinging else { return }
        let content = NSHostingView(rootView: RingView(stop: stop))
        content.setFrameSize(content.fittingSize)
        // Non-activating, so it doesn't take the keyboard away from what you're typing in.
        let panel = NSPanel(
            contentRect: content.frame, styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.contentView = content
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.center()
        panel.orderFrontRegardless()
        self.panel = panel
    }
}

struct RingView: View {
    let stop: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "bell.and.waves.left.and.right.fill").font(.system(size: 40))
                .foregroundStyle(Color.brand).accessibilityHidden(true)
            Text("Your phone is looking for this Mac").font(.title3.weight(.semibold))
            Button(action: stop) { Text("Stop").frame(width: 160) }
                .buttonStyle(.borderedProminent).tint(.brand).controlSize(.large)
                .keyboardShortcut(.defaultAction)
        }
        .padding(28)
    }
}

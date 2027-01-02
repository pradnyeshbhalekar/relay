import AudioToolbox
import CoreAudio
import Foundation

/// What plays on this Mac and how loud, for the phone.
struct MacMedia: Equatable, Sendable {
    /// From 0 to 100. Nil if the speakers have no volume of their own, such as some monitors.
    var volume: Int?
    var isMuted = false
    var title, artist: String?
    var isPlaying: Bool?
}

/// Lets the phone play, pause and skip, change the volume, and lock the screen.
@MainActor
final class MacControls {
    private let companion: Companion
    private var watching: Task<Void, Never>?
    private var playing = Playing()

    init(companion: Companion) {
        self.companion = companion
        companion.onMacWatch = { [weak self] in self?.watch($0) }
        companion.onMacControl = { [weak self] in
            guard let self else { return .commandFailed }
            return run($0)
        }
    }

    /// Only while the phone shows the controls, so it costs nothing the rest of the time.
    private func watch(_ isOn: Bool) {
        watching?.cancel()
        watching = nil
        guard isOn else { return }
        watching = Task { [weak self] in
            var sent: MacMedia?
            while !Task.isCancelled, let self, companion.state == .connected {
                playing = await Self.nowPlaying()
                guard !Task.isCancelled else { return }
                let media = current
                if media != sent {
                    companion.sendMedia(media)
                    sent = media
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private var current: MacMedia {
        MacMedia(volume: Speakers.volume, isMuted: Speakers.isMuted,
            title: playing.title, artist: playing.artist, isPlaying: playing.isPlaying)
    }

    private func run(_ control: Companion.MacControl) -> RelayError? {
        let worked = switch control {
        case .playPause: Self.send(.playPause)
        case .next: Self.send(.next)
        case .previous: Self.send(.previous)
        case .volume(let level): Speakers.setVolume(level)
        case .mute(let isOn): Speakers.setMuted(isOn)
        // The same steps as the volume keys.
        case .louder: Speakers.volume.map { Speakers.setVolume($0 + 6) } ?? false
        case .quieter: Speakers.volume.map { Speakers.setVolume($0 - 6) } ?? false
        case .lock: Self.lock()
        }
        guard worked else { return .commandFailed }
        switch control {
        case .playPause, .next, .previous:
            // Shows the new song soon, rather than at the next look.
            if watching != nil {
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    if watching != nil { watch(true) }
                }
            }
        default: break
        }
        return nil
    }

    // MARK: Playing

    private enum Command: UInt32 { case playPause = 2, next = 4, previous = 5 }

    private static let mediaRemote = dlopen(
        "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW)

    /// The same as the media keys, without needing permission to press keys. Not a public part of macOS.
    private static func send(_ command: Command) -> Bool {
        guard let function = dlsym(mediaRemote, "MRMediaRemoteSendCommand") else { return false }
        return unsafeBitCast(function, to: (@convention(c) (UInt32, CFDictionary?) -> Bool).self)(command.rawValue, nil)
    }

    struct Playing: Decodable, Sendable { var title, artist: String?; var isPlaying: Bool? }

    /// macOS only tells its own programs what's playing, and osascript is one.
    nonisolated static let playingScript = """
            $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
            function playing() {
              const request = $.NSClassFromString('MRNowPlayingRequest'), item = request.localNowPlayingItem;
              if (!item || item.isNil()) return '{}';
              const info = item.nowPlayingInfo;
              const text = name => {
                const value = info.valueForKey('kMRMediaRemoteNowPlayingInfo' + name);
                return value && !value.isNil() ? String(value.js).slice(0, 200) : null;
              };
              return JSON.stringify({ title: text('Title'), artist: text('Artist'), isPlaying: !!request.localIsPlaying });
            }
            """

    @concurrent
    nonisolated static func nowPlaying() async -> Playing {
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", playingScript + "\nfunction run() { return playing(); }"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return Playing() }
        let late = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 3, execute: late)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        late.cancel()
        return (try? JSONDecoder().decode(Playing.self, from: data)) ?? Playing()
    }

    // MARK: Locking

    /// The same as Lock Screen in the Apple menu. Not a public part of macOS either.
    private static func lock() -> Bool {
        guard let login = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW),
            let function = dlsym(login, "SACLockScreenImmediate") else { return false }
        return unsafeBitCast(function, to: (@convention(c) () -> Int32).self)() == 0
    }
}

/// The sound output macOS uses right now.
enum Speakers {
    static var device: AudioDeviceID? {
        var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != 0 ? device : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        .init(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private static let volumeSelector = kAudioHardwareServiceDeviceProperty_VirtualMainVolume

    private static func canSet(_ selector: AudioObjectPropertySelector, on device: AudioDeviceID) -> Bool {
        var address = address(selector), canSet = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(device, &address, &canSet) == noErr && canSet.boolValue
    }

    static var volume: Int? {
        guard let device, canSet(volumeSelector, on: device) else { return nil }
        var address = address(volumeSelector), value = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return Int((value * 100).rounded())
    }

    static var isMuted: Bool {
        guard let device else { return false }
        var address = address(kAudioDevicePropertyMute), value = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    static func setVolume(_ level: Int) -> Bool {
        guard let device, canSet(volumeSelector, on: device) else { return false }
        var address = address(volumeSelector), value = Float32(min(max(level, 0), 100)) / 100
        let worked = AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) == noErr
        // Like the volume keys.
        if worked && level > 0 && isMuted { _ = setMuted(false) }
        return worked
    }

    static func setMuted(_ isOn: Bool) -> Bool {
        guard let device, canSet(kAudioDevicePropertyMute, on: device) else { return false }
        var address = address(kAudioDevicePropertyMute), value: UInt32 = isOn ? 1 : 0
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }
}

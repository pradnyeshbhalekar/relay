import AppKit
import CoreAudio
import Foundation

/// Tells the phone what this Mac plays, for the card in its notifications.
/// macOS says when sound starts, so nothing runs until then.
@MainActor
final class PlayingWatch {
    private let companion: Companion
    private var isOn = false
    private var device: AudioDeviceID?
    private var helper: Process?
    private var ending: Task<Void, Never>?
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var soundListener: AudioObjectPropertyListenerBlock?

    init(companion: Companion) {
        self.companion = companion
        companion.onMacCard = { [weak self] in self?.watch($0) }
    }

    /// Every new connection asks again, and hears everything again.
    private func watch(_ isOn: Bool) {
        stopHelper()
        self.isOn = isOn
        if isOn && deviceListener == nil {
            let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in Task { @MainActor in self?.followDevice() } }
            deviceListener = listener
            var address = Self.defaultDevice
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        }
        if !isOn, let listener = deviceListener {
            var address = Self.defaultDevice
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
            deviceListener = nil
        }
        followDevice()
    }

    private func followDevice() {
        var address = Self.isRunning
        if let device, let soundListener { AudioObjectRemovePropertyListenerBlock(device, &address, .main, soundListener) }
        device = isOn ? Speakers.device : nil
        soundListener = nil
        if let device {
            let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in Task { @MainActor in self?.soundChanged() } }
            soundListener = listener
            AudioObjectAddPropertyListenerBlock(device, &address, .main, listener)
        }
        soundChanged()
    }

    private func soundChanged() {
        ending?.cancel()
        ending = nil
        if hasSound { return startHelper() }
        guard helper != nil else { return }
        // Long enough for it to notice the pause, and for the gap between two songs.
        ending = Task {
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { stopHelper() }
        }
    }

    private var hasSound: Bool {
        guard let device else { return false }
        var address = Self.isRunning, value = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    private static let defaultDevice = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    private static let isRunning = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    // MARK: Helper

    /// One osascript that stays and only speaks when something changes. It ends by itself if Relay is gone.
    private func startHelper() {
        guard helper == nil, isOn, companion.state == .connected else { return }
        let script = MacControls.playingScript + """

            ObjC.import('unistd');
            const output = $.NSFileHandle.fileHandleWithStandardOutput;
            const say = text => output.writeData($(text + '\\n').dataUsingEncoding($.NSUTF8StringEncoding));
            const wait = seconds => $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(seconds));
            const named = name => $.NSClassFromString(name);
            const exists = thing => thing && !thing.isNil();

            // Changes with the song and with its cover. Null if it has none.
            function coverName() {
              const item = named('MRNowPlayingRequest').localNowPlayingItem;
              if (!exists(item) || !exists(item.metadata) || !item.metadata.artworkAvailable) return null;
              const info = item.nowPlayingInfo, text = name => {
                const value = info.valueForKey('kMRMediaRemoteNowPlayingInfo' + name);
                return exists(value) ? String(value.js) : '';
              };
              return text('Title') + '\\n' + text('ArtworkIdentifier');
            }
            function cover() {
              const path = named('MRNowPlayingRequest').localNowPlayingPlayerPath;
              const setup = named('MRNowPlayingControllerConfiguration').alloc
                .initWithDestination(named('MRDestination').alloc.initWithPlayerPath(path));
              const wanted = named('MRPlaybackQueueRequest').defaultPlaybackQueueRequest;
              // From 600 on, macOS can answer with a tiny one instead.
              wanted.setArtworkWidth(512);
              wanted.setArtworkHeight(512);
              wanted.setIncludeMetadata(true);
              setup.setRequestPlaybackQueue(true);
              setup.setPlaybackQueueRequest(wanted);
              setup.setSingleShot(true);
              const loader = named('MRNowPlayingController').alloc.initWithConfiguration(setup);
              loader.beginLoadingUpdates;
              for (let i = 0; i < 20; i++) {
                wait(0.1);
                const answer = loader.response;
                if (!exists(answer) || !exists(answer.playbackQueue)) continue;
                const item = answer.playbackQueue.contentItems.firstObject;
                if (exists(item) && exists(item.artwork) && exists(item.artwork.imageData))
                  return item.artwork.imageData.base64EncodedStringWithOptions(0).js;
              }
              return null;
            }
            function run() {
              let last = '', lastCover = null, tries = 0;
              while ($.getppid() !== 1) {
                const now = playing();
                if (now !== last) { last = now; say(now); }
                // Without the cover, there's still the song.
                try {
                  const name = coverName();
                  if (name !== lastCover) { lastCover = name; tries = name ? 3 : 0; }
                  if (tries > 0) {
                    const data = cover();
                    tries = data ? 0 : tries - 1;
                    if (data && coverName() === name) say(JSON.stringify({ cover: data, title: name.split('\\n')[0].slice(0, 200) }));
                  }
                } catch (error) { tries = 0; }
                wait(1);
              }
            }
            """
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", script]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return }
        helper = process
        Task { [weak self] in
            do {
                for try await line in output.fileHandleForReading.bytes.lines {
                    guard let self, helper === process else { return }
                    hear(line)
                }
            } catch {}
            if let self, helper === process { helper = nil }
        }
    }

    private func stopHelper() {
        ending?.cancel()
        ending = nil
        helper?.terminate()
        helper = nil
    }

    private struct Cover: Decodable { let cover: Data; let title: String }

    /// Most are small JPEGs already. Nil if it isn't a picture.
    private static func small(_ data: Data) -> Data? {
        guard let picture = NSBitmapImageRep(data: data) else { return nil }
        let small = data.count <= 100_000 ? data : picture.representation(using: .jpeg, properties: [.compressionFactor: 0.7])
        return small.flatMap { $0.count <= 200_000 ? $0 : nil }
    }

    private func hear(_ line: String) {
        guard companion.state == .connected else { return stopHelper() }
        if let cover = try? JSONDecoder().decode(Cover.self, from: Data(line.utf8)) {
            // Away from home it would go over mobile data.
            if !companion.isAway, let data = Self.small(cover.cover) { companion.sendCover(data, of: cover.title) }
            return
        }
        guard let playing = try? JSONDecoder().decode(MacControls.Playing.self, from: Data(line.utf8)) else { return }
        companion.sendMedia(MacMedia(
            volume: Speakers.volume, isMuted: Speakers.isMuted,
            title: playing.title, artist: playing.artist, isPlaying: playing.isPlaying))
    }
}

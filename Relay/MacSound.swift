import AVFoundation
import Observation
import os

/// The Mac's microphone and speakers during a call. Sound is 16 kHz, mono, 16 bit, in pieces of 20 ms.
protocol CallAudioDevice: AnyObject, Sendable {
    func start(onPiece: @escaping @Sendable (Data) -> Void) throws
    func play(_ piece: Data)
    func stop()
}

/// Moves a call's sound between the phone and this Mac. Nothing is recorded or saved.
@MainActor @Observable
final class MacSound {
    enum State: Equatable { case off, starting, on }

    private(set) var state = State.off
    private(set) var error: RelayError?

    @ObservationIgnored private let companion: Companion
    @ObservationIgnored private let device: any CallAudioDevice
    @ObservationIgnored private let allowMicrophone: () async -> Bool
    @ObservationIgnored private let startHelper: (_ secret: String) async throws -> Void
    /// Tells the current attempt apart from an earlier one that is still finishing.
    @ObservationIgnored private var session = ""
    @ObservationIgnored private var preparing: Task<Void, Never>?

    init(
        companion: Companion, device: any CallAudioDevice = MacAudio(),
        allowMicrophone: @escaping () async -> Bool = { await AVCaptureDevice.requestAccess(for: .audio) },
        startHelper: @escaping (_ secret: String) async throws -> Void = { try await PhoneSetup.startSoundHelper(secret: $0) }
    ) {
        self.companion = companion
        self.device = device
        self.allowMicrophone = allowMicrophone
        self.startHelper = startHelper
        companion.onSound = { [weak self] in
            if self?.state == .on { self?.device.play($0) }
        }
        companion.onSoundEnded = { [weak self] in
            if $0 == self?.session { self?.stop() }
        }
    }

    /// Asks ahead of time, so that macOS doesn't ask while a call is ringing. It only asks once.
    func askForMicrophone() {
        Task { _ = await allowMicrophone() }
    }

    /// Gets everything ready before a call is picked up, so that moving it then is quick. Android only hands
    /// over the sound after that, and refuses until then, which also shows that the helper is running.
    func prepare() {
        guard state == .off, preparing == nil else { return }
        preparing = Task { [self] in
            defer { preparing = nil }
            guard await allowMicrophone() else { return }
            let trial = UUID().uuidString
            // Any problem comes up again, and is shown, when the call is moved.
            do {
                try await connect(trial)
                companion.stopSound(trial)
            } catch {}
        }
    }

    /// Whether the helper on the phone runs. Without a call the phone refuses the sound, which shows that it does.
    func hasHelper() async -> Bool {
        // A call is using it, or about to.
        guard state == .off, preparing == nil else { return true }
        let trial = UUID().uuidString
        do {
            try await companion.startSound(trial)
            companion.stopSound(trial)
        } catch RelayError.soundHelperMissing { return false } catch {}
        return true
    }

    /// Ahead of the next call, so that it has nothing to wait for.
    func startHelperNow() async throws {
        guard state == .off, preparing == nil else { return }
        let starting = Task { [self] in
            let trial = UUID().uuidString
            do {
                try await connect(trial)
                companion.stopSound(trial)
            } catch RelayError.soundRefused {}
        }
        // A call that starts now waits for this one.
        preparing = Task { _ = await starting.result }
        defer { preparing = nil }
        try await starting.value
    }

    /// `isNewCall` is for a call that was picked up just now, which Android can take a moment to notice.
    func start(isNewCall: Bool = false) {
        guard state == .off else { return }
        state = .starting
        error = nil
        let session = UUID().uuidString
        self.session = session
        Task { [self] in
            do {
                await preparing?.value
                guard await allowMicrophone() else { throw RelayError.microphoneNotAllowed }
                var tries = isNewCall ? 6 : 1
                while true {
                    guard self.session == session else { return }
                    tries -= 1
                    do { try await connect(session); break } catch RelayError.soundRefused where tries > 0 {
                        try await Task.sleep(for: .milliseconds(300))
                    }
                }
                // The call may have ended while this was starting.
                guard self.session == session else { return companion.stopSound(session) }
                try device.start { [weak self] piece in
                    Task { @MainActor in self?.send(piece, session: session) }
                }
                state = .on
            } catch {
                guard self.session == session else { return }
                stop()
                self.error = error as? RelayError ?? .macSoundFailed
            }
        }
    }

    /// The sound goes back to the phone, and the call continues.
    func stop() {
        guard state != .off else { return }
        companion.stopSound(session)
        session = ""
        state = .off
        device.stop()
    }

    func callEnded() {
        stop()
        error = nil
    }

    private func send(_ piece: Data, session: String) {
        guard state == .on, self.session == session, companion.audio?.muted != true else { return }
        companion.sendSound(piece)
    }

    private func connect(_ session: String) async throws {
        do { return try await companion.startSound(session) } catch RelayError.soundHelperMissing {}
        // It stops when the phone restarts, so it's started when it's first needed.
        let secret = PhoneSetup.newSecret()
        try await startHelper(secret)
        try await companion.saveSoundSecret(secret)
        for _ in 1...10 {
            try await Task.sleep(for: .milliseconds(500))
            do { return try await companion.startSound(session) } catch RelayError.soundHelperMissing {}
        }
        throw RelayError.soundHelperFailed
    }
}

/// Used from its own queue and from macOS's audio threads, so nothing here belongs to the main thread.
final class MacAudio: CallAudioDevice, @unchecked Sendable {
    static let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!

    private let queue = DispatchQueue(label: "relay.sound", qos: .userInteractive)
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var onPiece: (@Sendable (Data) -> Void)?
    private var observer: (any NSObjectProtocol)?
    private var waiting = 0
    private var heard = SoundMeter(name: "From the phone")

    func start(onPiece: @escaping @Sendable (Data) -> Void) throws {
        try queue.sync {
            self.onPiece = onPiece
            try startEngine()
        }
    }

    func stop() {
        queue.sync {
            onPiece = nil
            stopEngine()
        }
    }

    func play(_ piece: Data) {
        queue.async { [self] in
            heard.add(piece)
            // More than about 200 ms waiting would be heard as a delay, so skip ahead instead.
            guard let player, let engine, engine.isRunning, waiting < 10, let buffer = Self.buffer(from: piece) else { return }
            waiting += 1
            player.scheduleBuffer(buffer, completionCallbackType: .dataConsumed) { [weak self] _ in
                self?.queue.async { [weak self] in self?.waiting -= 1 }
            }
            // Starts with a little in hand, to cover gaps in the Wi-Fi.
            if !player.isPlaying && waiting >= 3 { player.play() }
        }
    }

    private func startEngine() throws {
        stopEngine()
        let engine = AVAudioEngine(), player = AVAudioPlayerNode()
        let input = engine.inputNode
        // Echo cancellation, so the other person doesn't hear themselves through the Mac's speakers.
        try input.setVoiceProcessingEnabled(true)
        // Its own boost also lifts the room's noise and distorts, so VoiceLevel does that instead.
        input.isVoiceProcessingAGCEnabled = false
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: Self.format)
        let source = input.outputFormat(forBus: 0)
        guard source.sampleRate > 0, let cutter = PieceCutter(from: source), let onPiece else {
            throw RelayError.macSoundFailed
        }
        // Echo cancellation only starts if the speakers run at the microphone's rate, which isn't always the default.
        engine.connect(
            engine.mainMixerNode, to: engine.outputNode,
            format: AVAudioFormat(standardFormatWithSampleRate: source.sampleRate, channels: 2))
        let level = VoiceLevel()
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(source.sampleRate / 50), format: source) { buffer, _ in
            cutter.cut(buffer).map(level.adjust).forEach(onPiece)
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
        self.player = player
        waiting = 0
        // Such as when headphones are connected or taken off.
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            self?.queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, self.onPiece != nil, self.engine?.isRunning != true else { return }
                try? startEngine()
            }
        }
    }

    private func stopEngine() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        player?.stop()
        engine?.stop()
        engine = nil
        player = nil
    }

    static func buffer(from piece: Data) -> AVAudioPCMBuffer? {
        let count = piece.count / 2
        guard count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
            let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        piece.withUnsafeBytes { raw in
            for index in 0..<count {
                let sample = raw.loadUnaligned(fromByteOffset: index * 2, as: Int16.self)
                samples[index] = Float(Int16(littleEndian: sample)) / 32768
            }
        }
        return buffer
    }
}

/// Turns the microphone's sound into the pieces the phone expects. Only used by one audio thread at a time.
final class PieceCutter: @unchecked Sendable {
    static let size = 640

    private let mono: AVAudioFormat
    private let converter: AVAudioConverter
    private var rest = Data()

    init?(from source: AVAudioFormat) {
        guard let mono = AVAudioFormat(standardFormatWithSampleRate: source.sampleRate, channels: 1),
            let converter = AVAudioConverter(from: mono, to: MacAudio.format) else { return nil }
        self.mono = mono
        self.converter = converter
    }

    func cut(_ buffer: AVAudioPCMBuffer) -> [Data] {
        // With echo cancellation there can be many channels, and the first is the cleaned up voice.
        guard buffer.frameLength > 0, let from = buffer.floatChannelData?[0],
            let first = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: buffer.frameLength),
            let to = first.floatChannelData?[0] else { return [] }
        first.frameLength = buffer.frameLength
        let step = buffer.stride
        for index in 0..<Int(buffer.frameLength) { to[index] = from[index * step] }

        let room = AVAudioFrameCount(Double(buffer.frameLength) * 16_000 / mono.sampleRate) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: MacAudio.format, frameCapacity: room) else { return [] }
        nonisolated(unsafe) var next: AVAudioPCMBuffer? = first
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            defer { next = nil }
            status.pointee = next == nil ? .noDataNow : .haveData
            return next
        }
        guard error == nil, let samples = output.floatChannelData?[0] else { return [] }
        for index in 0..<Int(output.frameLength) {
            let sample = Int16(max(-1, min(1, samples[index])) * 32767).littleEndian
            withUnsafeBytes(of: sample) { rest.append(contentsOf: $0) }
        }
        var pieces: [Data] = []
        while rest.count >= Self.size {
            pieces.append(Data(rest.prefix(Self.size)))
            rest = Data(rest.dropFirst(Self.size))
        }
        return pieces
    }
}

/// Brings a quiet voice up to a normal level, without lifting the room's noise between words.
/// Only used by one audio thread at a time.
final class VoiceLevel: @unchecked Sendable {
    private static let target: Float = 0.1, most: Float = 12

    private var gain: Float = 4
    private var noise: Float = 0.001
    private var sent = SoundMeter(name: "To the phone")

    func adjust(_ piece: Data) -> Data {
        var samples = SoundMeter.samples(piece)
        guard !samples.isEmpty else { return piece }
        let level = SoundMeter.level(samples)
        // Follows the quietest moments, and rises by about 2 dB a second.
        noise = max(0.0001, min(level, noise * 1.005))
        let before = gain
        if level > 0.001, level > noise * 3 {
            let wanted = max(1, min(Self.most, Self.target / level))
            // Turned down quickly but up slowly, so the volume doesn't jump between words.
            gain += (wanted - gain) * (wanted < gain ? 0.3 : 0.03)
        }
        for index in samples.indices {
            let step = Float(index + 1) / Float(samples.count)
            samples[index] = Self.soften(samples[index] * (before + (gain - before) * step))
        }
        var result = Data(capacity: piece.count)
        for sample in samples { withUnsafeBytes(of: Int16(sample * 32767).littleEndian) { result.append(contentsOf: $0) } }
        sent.add(result)
        return result
    }

    /// Rounds off the loudest parts, so they never reach the maximum.
    private static func soften(_ sample: Float) -> Float {
        let size = abs(sample)
        guard size > 0.6 else { return sample }
        return (0.6 + 0.35 * tanh((size - 0.6) / 0.35)) * (sample < 0 ? -1 : 1)
    }
}

/// Logs how loud a call's sound is every 5 seconds, to find problems. Never the sound itself.
struct SoundMeter {
    private static let log = Logger(subsystem: "local.relay.Relay", category: "sound")

    let name: String
    private var pieces = 0, silent = 0
    private var power: Float = 0

    init(name: String) { self.name = name }

    mutating func add(_ piece: Data) {
        let level = Self.level(Self.samples(piece))
        pieces += 1
        power += level * level
        if level == 0 { silent += 1 }
        guard pieces == 250 else { return }
        let average = 10 * log10(power / 250 + 1e-12)
        let (name, silent) = (name, silent)
        Self.log.notice("\(name, privacy: .public): \(Int(average), privacy: .public) dB, \(silent, privacy: .public) of 250 silent")
        self = SoundMeter(name: name)
    }

    static func samples(_ piece: Data) -> [Float] {
        piece.withUnsafeBytes { raw in
            (0..<piece.count / 2).map { Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self))) / 32768 }
        }
    }

    static func level(_ samples: [Float]) -> Float {
        samples.isEmpty ? 0 : (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
    }
}

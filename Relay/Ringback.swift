import AVFoundation

/// The tone you hear while the other phone rings. Android doesn't share the network's own before they pick up, so Relay makes one.
@MainActor
final class RingbackTone: RingPlayer {
    private var player: AVAudioPlayer?

    func play() -> Bool {
        player = try? AVAudioPlayer(data: Self.sound)
        player?.numberOfLoops = -1
        return player?.play() == true
    }

    func stop() {
        player?.stop()
        player = nil
    }

    /// Two soft tones and a pause, as a WAV file.
    static let sound: Data = {
        let rate = 16_000.0, tone = 0.4, starts = [0.0, 0.6], length = 3.0, fade = 0.02
        var samples = Data()
        for index in 0..<Int(rate * length) {
            let time = Double(index) / rate
            var level = 0.0
            if let start = starts.first(where: { time >= $0 && time < $0 + tone }) {
                // Without the fade, each tone would start and end with a click.
                let edge = min(time - start, start + tone - time)
                level = 0.12 * min(edge / fade, 1) * (sin(2 * .pi * 400 * time) + sin(2 * .pi * 450 * time)) / 2
            }
            append(Int16(level * 32767), to: &samples)
        }
        var file = Data("RIFF".utf8)
        append(UInt32(36 + samples.count), to: &file)
        file += Data("WAVEfmt ".utf8)
        append(UInt32(16), to: &file)
        append(UInt16(1), to: &file) // plain samples
        append(UInt16(1), to: &file) // one channel
        append(UInt32(rate), to: &file)
        append(UInt32(rate) * 2, to: &file)
        append(UInt16(2), to: &file)
        append(UInt16(16), to: &file)
        file += Data("data".utf8)
        append(UInt32(samples.count), to: &file)
        return file + samples
    }()

    private static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
}

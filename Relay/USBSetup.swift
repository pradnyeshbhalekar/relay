import Foundation

/// The one step Android only allows over a cable: letting the phone app see and control calls.
/// It's needed once, and lasts until the phone app is uninstalled. Relay uses adb for nothing else.
enum USBSetup {
    private static let paths = ["/opt/homebrew/bin/adb", "/usr/local/bin/adb"]

    /// In the background, so the app never freezes while waiting.
    @concurrent
    static func allowCalls() async throws {
        // "-d" is the phone on the cable, never one connected over Wi-Fi.
        let result = try run(["-d", "shell", "appops set local.relay.companion MANAGE_ONGOING_CALLS allow"])
        if result.output.contains("unauthorized") { throw RelayError.cableNotAllowed }
        if result.output.contains("no devices") { throw RelayError.cableMissing }
        // "appops" can report an error and still exit normally.
        guard result.status == 0, !result.output.contains("Error") else { throw RelayError.commandFailed }
    }

    private static func run(_ arguments: [String]) throws -> (status: Int32, output: String) {
        guard let path = paths.first(where: FileManager.default.isExecutableFile) else {
            throw RelayError.adbMissing
        }
        let process = Process()
        let pipe = Pipe()
        let finished = DispatchSemaphore(value: 0)
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { throw RelayError.commandFailed }

        // Read while the command runs, because a long contact list can fill the pipe.
        // Non-blocking, because adb's background server could keep the pipe open.
        let descriptor = pipe.fileHandleForReading.fileDescriptor
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        func drain() {
            while true {
                let count = read(descriptor, &buffer, buffer.count)
                guard count > 0 else { break }
                data.append(contentsOf: buffer[0..<count])
            }
        }
        let deadline = DispatchTime.now() + 8
        while finished.wait(timeout: .now() + 0.02) == .timedOut {
            drain()
            if DispatchTime.now() > deadline {
                process.terminate()
                throw RelayError.timedOut
            }
        }
        drain()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

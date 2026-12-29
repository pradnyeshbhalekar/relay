import Foundation

// Everything that talks to the phone lives in this file.
// It has no UI code, so new phone features can be added here later.

enum CallState: Equatable, Sendable {
    case idle, ringing, onCall, unknown
}

enum ADBError: Error, Equatable {
    case adbMissing
    case disconnected
    case unauthorized
    case offline
    case multipleDevices
    case invalidNumber
    case notRinging
    case notOnCall
    case alreadyOnCall
    case timedOut
    case commandFailed

    var message: String {
        switch self {
        case .adbMissing:
            "adb isn't installed. In Terminal, run: brew install --cask android-platform-tools"
        case .disconnected:
            "Phone disconnected. Plug in the Pixel and check that USB debugging is on."
        case .unauthorized:
            "Phone unauthorized. Unlock the Pixel and tap Allow on “Allow USB debugging?”"
        case .offline:
            "The phone isn't responding. Unplug the cable and plug it back in."
        case .multipleDevices:
            "More than one device connected. Unplug the others and turn off Wireless debugging."
        case .invalidNumber:
            "Invalid number. Use 3 to 20 digits, with an optional + at the start and no spaces."
        case .notRinging:
            "The phone isn't ringing."
        case .notOnCall:
            "There's no call to hang up."
        case .alreadyOnCall:
            "The phone is already ringing or on a call."
        case .timedOut:
            "The phone took too long to respond. Check its screen before trying again."
        case .commandFailed:
            "The phone didn't accept that command. Check its screen and try again."
        }
    }
}

struct ADBClient: Sendable {
    private static let paths = ["/opt/homebrew/bin/adb", "/usr/local/bin/adb"]

    // MARK: Phone actions

    func callState() async throws -> CallState {
        try await callState(on: connectedDevice())
    }

    func dial(_ number: String) async throws {
        // Checked before any command runs: the phone's shell will parse this text.
        guard Self.isValidNumber(number) else { throw ADBError.invalidNumber }
        let device = try await connectedDevice()
        let state = try await callState(on: device)
        guard state == .idle || state == .unknown else { throw ADBError.alreadyOnCall }
        let output = try await shell(
            "am start -a android.intent.action.CALL -d tel:\(number)", on: device)
        // "am" can report an error and still exit normally.
        // The output may contain the number, so it is never shown or logged.
        if output.contains("Error") || output.contains("Exception") {
            throw ADBError.commandFailed
        }
    }

    func answer() async throws {
        let device = try await connectedDevice()
        guard try await callState(on: device) == .ringing else { throw ADBError.notRinging }
        _ = try await shell("input keyevent KEYCODE_CALL", on: device)
    }

    /// Ends the current call, or declines one that is ringing.
    func hangUp() async throws {
        let device = try await connectedDevice()
        // With no call in progress, this key would turn the phone's screen off instead.
        let state = try await callState(on: device)
        guard state == .onCall || state == .ringing else { throw ADBError.notOnCall }
        _ = try await shell("input keyevent KEYCODE_ENDCALL", on: device)
    }

    // MARK: Checks and parsing

    static func isValidNumber(_ number: String) -> Bool {
        let digits = number.hasPrefix("+") ? number.dropFirst() : Substring(number)
        return (3...20).contains(digits.utf8.count)
            && digits.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
    }

    /// Reads `adb devices` output and returns the serial of the only usable device.
    static func parseDevice(_ output: String) throws -> String {
        let devices = output.split(whereSeparator: \.isNewline)
            .map { $0.split(separator: "\t") }
            .filter { $0.count >= 2 }
        guard devices.count <= 1 else { throw ADBError.multipleDevices }
        guard let device = devices.first else { throw ADBError.disconnected }
        switch device[1] {
        case "device": return String(device[0])
        case "unauthorized", "authorizing": throw ADBError.unauthorized
        default: throw ADBError.offline
        }
    }

    /// With two SIMs there are two lines. Ringing wins, then on a call.
    static func parseCallState(_ output: String) -> CallState {
        let values = output.split(whereSeparator: \.isNewline).compactMap { line -> Int? in
            guard let range = line.range(of: "mCallState=") else { return nil }
            return Int(line[range.upperBound...].prefix(while: \.isNumber))
        }
        if values.contains(1) { return .ringing }
        if values.contains(2) { return .onCall }
        return values.contains(0) ? .idle : .unknown
    }

    // MARK: Running adb

    private func connectedDevice() async throws -> String {
        let result = try await run(["devices"])
        guard result.status == 0 else { throw ADBError.commandFailed }
        return try Self.parseDevice(result.output)
    }

    private func callState(on device: String) async throws -> CallState {
        // Filtered on the phone, because the full output can include phone numbers.
        // "|| true" stops "no match" from counting as a failed command.
        let output = try await shell(
            "dumpsys telephony.registry | grep mCallState || true", on: device)
        return Self.parseCallState(output)
    }

    private func shell(_ command: String, on device: String) async throws -> String {
        let result = try await run(["-s", device, "shell", command])
        guard result.status == 0 else { throw ADBError.commandFailed }
        return result.output
    }

    private func run(_ arguments: [String]) async throws -> (status: Int32, output: String) {
        // Runs on a background thread, so the app never freezes while waiting.
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try Self.runBlocking(arguments) })
            }
        }
    }

    private static func runBlocking(_ arguments: [String]) throws -> (status: Int32, output: String) {
        guard let path = paths.first(where: FileManager.default.isExecutableFile) else {
            throw ADBError.adbMissing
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
        do { try process.run() } catch { throw ADBError.commandFailed }

        if finished.wait(timeout: .now() + 8) == .timedOut {
            process.terminate()
            throw ADBError.timedOut
        }

        // Every command here prints far less than a pipe holds, so reading after exit is safe.
        // Non-blocking, because adb's background server could keep the pipe open.
        let descriptor = pipe.fileHandleForReading.fileDescriptor
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = read(descriptor, &buffer, buffer.count)
            guard count > 0 else { break }
            data.append(contentsOf: buffer[0..<count])
        }
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

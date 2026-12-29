import Foundation

// Everything that talks to the phone lives in this file.
// It has no UI code, so new phone features can be added here later.

enum CallState: Equatable, Sendable {
    /// `calling` is an outgoing call that hasn't been picked up yet.
    case idle, ringing, calling, onCall, unknown
}

struct PhoneStatus: Equatable, Sendable {
    let callState: CallState
    /// Only known while the phone rings, and nil if the caller hides their number.
    let incomingNumber: String?
}

struct Contact: Identifiable, Hashable, Sendable {
    let name: String
    let number: String
    let isFavorite: Bool
    var id: String { name + "\n" + number }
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
    case contactsUnavailable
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
        case .contactsUnavailable:
            "Couldn't read contacts from the phone. Unlock it, then click the reload button."
        case .commandFailed:
            "The phone didn't accept that command. Check its screen and try again."
        }
    }
}

struct ADBClient: Sendable {
    private static let paths = ["/opt/homebrew/bin/adb", "/usr/local/bin/adb"]

    // MARK: Phone actions

    func status() async throws -> PhoneStatus {
        try await status(on: connectedDevice())
    }

    func dial(_ number: String) async throws {
        // Checked before any command runs: the phone's shell will parse this text.
        guard Self.isValidNumber(number) else { throw ADBError.invalidNumber }
        let device = try await connectedDevice()
        let state = try await status(on: device).callState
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
        guard try await status(on: device).callState == .ringing else { throw ADBError.notRinging }
        _ = try await shell("input keyevent KEYCODE_CALL", on: device)
    }

    /// Ends the current call, or declines one that is ringing.
    func hangUp() async throws {
        let device = try await connectedDevice()
        // With no call in progress, this key would turn the phone's screen off instead.
        let state = try await status(on: device).callState
        guard state == .onCall || state == .calling || state == .ringing else { throw ADBError.notOnCall }
        _ = try await shell("input keyevent KEYCODE_ENDCALL", on: device)
    }

    /// Reads contacts that have a phone number. The result is never saved or logged.
    func contacts() async throws -> [Contact] {
        let device = try await connectedDevice()
        let output = try await shell(
            "content query --uri content://com.android.contacts/data/phones"
                + " --projection data1:starred:display_name", on: device)
        let contacts = Self.parseContacts(output)
        // "content" can report an error and still exit normally.
        if contacts.isEmpty && !output.contains("No result found") {
            throw ADBError.contactsUnavailable
        }
        return contacts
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
    /// Some phones may not report the precise state; then any outgoing call counts as on a call.
    static func parseCallState(_ output: String) -> CallState {
        let values = output.split(whereSeparator: \.isNewline).compactMap { line -> Int? in
            guard let range = line.range(of: "mCallState=") else { return nil }
            return Int(line[range.upperBound...].prefix(while: \.isNumber))
        }
        if values.contains(1) { return .ringing }
        if values.contains(2) {
            let label = "Foreground call state: "
            let precise = output.split(whereSeparator: \.isNewline).compactMap { line -> Int? in
                guard let range = line.range(of: label) else { return nil }
                return Int(line[range.upperBound...].prefix(while: \.isNumber))
            }
            // 1 is active, 3 is dialing, 4 is ringing at the other end.
            let isWaiting = precise.contains(3) || precise.contains(4)
            return isWaiting && !precise.contains(1) ? .calling : .onCall
        }
        return values.contains(0) ? .idle : .unknown
    }

    /// Each SIM lists its call state, then its incoming number. Only a ringing SIM's number counts.
    static func parseIncomingNumber(_ output: String) -> String? {
        var isRinging = false
        for line in output.split(whereSeparator: \.isNewline) {
            if let range = line.range(of: "mCallState=") {
                isRinging = line[range.upperBound...].hasPrefix("1")
            } else if isRinging, let range = line.range(of: "mCallIncomingNumber=") {
                let number = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
                if isValidNumber(number) { return number }
            }
        }
        return nil
    }

    /// Finds the contact's name even if only one of the numbers has a country code.
    static func contactName(for number: String, in contacts: [Contact]) -> String? {
        if let exact = contacts.first(where: { $0.number == number }) { return exact.name }
        func digits(_ text: String) -> Substring { text.drop { $0 == "+" || $0 == "0" } }
        let target = digits(number)
        let names = Set(contacts.filter {
            let other = digits($0.number)
            return min(target.count, other.count) >= 8
                && (target.hasSuffix(other) || other.hasSuffix(target))
        }.map(\.name))
        // If different people match, the number is safer than a wrong name.
        return names.count == 1 ? names.first : nil
    }

    /// Reads lines like `Row: 0 data1=+1 415-555-0123, starred=0, display_name=Sam`.
    /// The name comes last because it can contain commas.
    static func parseContacts(_ output: String) -> [Contact] {
        var seen = Set<String>()
        return output.split(separator: "\n").compactMap { line -> Contact? in
            guard line.hasPrefix("Row: "),
                let numberStart = line.range(of: " data1="),
                let starred = line.range(of: ", starred="),
                let nameStart = line.range(of: ", display_name="),
                numberStart.upperBound <= starred.lowerBound,
                starred.upperBound <= nameStart.lowerBound
            else { return nil }
            let number = String(line[numberStart.upperBound..<starred.lowerBound]
                .filter { $0 == "+" || $0.isNumber || $0.isLetter || "*#,;".contains($0) })
            let name = String(line[nameStart.upperBound...])
            // Contacts synced from several accounts appear more than once.
            guard isValidNumber(number), seen.insert(name + "\n" + number).inserted else { return nil }
            return Contact(
                name: name, number: number,
                isFavorite: line[starred.upperBound..<nameStart.lowerBound] == "1")
        }
        .sorted {
            if $0.isFavorite != $1.isFavorite { return $0.isFavorite }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    // MARK: Running adb

    private func connectedDevice() async throws -> String {
        let result = try await run(["devices"])
        guard result.status == 0 else { throw ADBError.commandFailed }
        return try Self.parseDevice(result.output)
    }

    private func status(on device: String) async throws -> PhoneStatus {
        // Filtered on the phone, so only the lines needed here reach the Mac.
        // "|| true" stops "no match" from counting as a failed command.
        let output = try await shell(
            "dumpsys telephony.registry | grep -E 'mCallState|mPreciseCallState|mCallIncomingNumber' || true", on: device)
        return PhoneStatus(
            callState: Self.parseCallState(output),
            incomingNumber: Self.parseIncomingNumber(output))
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
                throw ADBError.timedOut
            }
        }
        drain()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

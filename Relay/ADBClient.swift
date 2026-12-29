import Foundation

// Everything that talks to the phone lives here and in the other ADB files.
// None of them have UI code.

enum CallState: Equatable, Sendable {
    /// `calling` is an outgoing call that hasn't been picked up yet.
    case idle, ringing, calling, onCall, unknown
}

struct PhoneStatus: Equatable, Sendable {
    let callState: CallState
    /// Only known while the phone rings, and nil if the caller hides their number.
    let incomingNumber: String?
    /// True when a second call rings while another is active or on hold.
    let isSecondCall: Bool
}

struct Contact: Identifiable, Hashable, Sendable {
    let name: String
    let number: String
    let isFavorite: Bool
    var id: String { name + "\n" + number }
}

/// The companion app reports its errors by these names too.
enum ADBError: String, Error {
    case adbMissing
    case disconnected
    case unauthorized
    case offline
    case multipleDevices
    case invalidNumber
    case notRinging
    case notOnCall
    case alreadyOnCall
    case secondCallRinging
    case timedOut
    case contactsUnavailable
    case companionMissing
    case phoneNotFound
    case callsNotAllowed
    case contactsNotAllowed
    case textsNotAllowed
    case textsUnavailable
    case textTooLong
    case noService
    case textNotSent
    case textUnconfirmed
    case audioNotChanged
    case notAWebLink
    case alertsNotAllowed
    case commandFailed

    var message: String {
        switch self {
        case .adbMissing:
            "adb isn't installed. In Terminal, run: brew install --cask android-platform-tools"
        case .disconnected:
            "Phone disconnected. Plug it in with USB debugging on, or turn on Wireless debugging on the same Wi-Fi."
        case .unauthorized:
            "Phone unauthorized. Unlock the Pixel and tap Allow on “Allow USB debugging?”"
        case .offline:
            "The phone isn't responding. Reconnect the cable, or turn Wireless debugging off and on."
        case .multipleDevices:
            "More than one device connected. Disconnect the others so only your Pixel is left."
        case .invalidNumber:
            "Invalid number. Use 3 to 20 digits, with an optional + at the start and no spaces."
        case .notRinging:
            "The phone isn't ringing."
        case .notOnCall:
            "There's no call to hang up."
        case .alreadyOnCall:
            "The phone is already ringing or on a call."
        case .secondCallRinging:
            "A second call is ringing. Use the phone to choose which call to end."
        case .timedOut:
            "The phone took too long to respond. Check its screen before trying again."
        case .contactsUnavailable:
            "Couldn't read contacts from the phone. Unlock it, then click the reload button."
        case .companionMissing:
            "The Relay app isn't installed on the phone."
        case .phoneNotFound:
            "Phone not found. Make sure it's on the same Wi-Fi as this Mac."
        case .callsNotAllowed:
            "Open Relay on the phone and tap Allow calls and contacts."
        case .contactsNotAllowed:
            "To see contacts, open Relay on the phone and tap Allow calls and contacts."
        case .textsNotAllowed:
            "To use texts, open Relay on the phone and tap Allow texts."
        case .textsUnavailable:
            "Couldn't read texts from the phone. Click the reload button to try again."
        case .textTooLong:
            "Not sent. A text can have up to 1,000 characters."
        case .noService:
            "Not sent. The phone has no mobile signal."
        case .textNotSent:
            "The text wasn't sent, or only part of it was. Check the chat on the phone."
        case .textUnconfirmed:
            "The phone didn't confirm the text. Check the chat there before trying again."
        case .audioNotChanged:
            "The phone couldn't switch the sound. Use the phone's call screen."
        case .notAWebLink:
            "Copy a web link first. It should start with https:// or http://."
        case .alertsNotAllowed:
            "Open Relay on the phone and tap Allow links and Ring my phone."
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
        let status = try await status(on: device)
        // The key can't say which call to end, so it could cut off the one you're on.
        guard !status.isSecondCall else { throw ADBError.secondCallRinging }
        let state = status.callState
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
        // A phone on both USB and Wi-Fi is listed twice, but it's still one phone.
        guard Set(devices.map { hardwareSerial(String($0[0])) }).count <= 1 else {
            throw ADBError.multipleDevices
        }
        // Prefer a working connection, then the cable.
        let ready = devices.filter { $0[1] == "device" }
        let candidates = ready.isEmpty ? devices : ready
        guard let device = candidates.first(where: { !$0[0].contains("._adb-tls") }) ?? candidates.first
        else { throw ADBError.disconnected }
        switch device[1] {
        case "device": return String(device[0])
        case "unauthorized", "authorizing": throw ADBError.unauthorized
        default: throw ADBError.offline
        }
    }

    /// Empty if any device can't answer, because it could be a different phone.
    static func allReady(_ output: String) -> [String] {
        let devices = output.split(whereSeparator: \.isNewline)
            .map { $0.split(separator: "\t") }
            .filter { $0.count >= 2 }
        return devices.allSatisfy { $0[1] == "device" } ? devices.map { String($0[0]) } : []
    }

    /// Over Wi-Fi, SERIAL is listed as `adb-SERIAL-abc123._adb-tls-connect._tcp`.
    private static func hardwareSerial(_ name: String) -> String {
        guard name.hasPrefix("adb-"), let end = name.range(of: "._adb-tls") else { return name }
        let parts = name[..<end.lowerBound].split(separator: "-")
        return parts.count >= 3 ? parts[1..<(parts.count - 1)].joined(separator: "-") : name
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
            let precise = preciseStates("Foreground", in: output)
            // 1 is active, 3 is dialing, 4 is ringing at the other end.
            let isWaiting = precise.contains(3) || precise.contains(4)
            return isWaiting && !precise.contains(1) ? .calling : .onCall
        }
        return values.contains(0) ? .idle : .unknown
    }

    static func parseIsSecondCall(_ output: String) -> Bool {
        guard parseCallState(output) == .ringing else { return false }
        // 1 is active, 2 is on hold, 6 is a waiting call.
        let current = preciseStates("Foreground", in: output) + preciseStates("Background", in: output)
        return current.contains(1) || current.contains(2)
            || preciseStates("Ringing", in: output).contains(6)
    }

    private static func preciseStates(_ kind: String, in output: String) -> [Int] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            guard let range = line.range(of: "\(kind) call state: ") else { return nil }
            return Int(line[range.upperBound...].prefix(while: \.isNumber))
        }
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

    /// True even if only one of the numbers has a country code.
    static func isSameNumber(_ first: String, _ second: String) -> Bool {
        func digits(_ text: String) -> Substring { Substring(tidyNumber(text)).drop { $0 == "+" || $0 == "0" } }
        let a = digits(first), b = digits(second)
        return min(a.count, b.count) >= 8 && (a.hasSuffix(b) || b.hasSuffix(a))
    }

    /// Removes spaces, dashes and brackets, but keeps anything that makes a number unusable.
    static func tidyNumber(_ number: String) -> String {
        number.filter { $0 == "+" || $0.isNumber || $0.isLetter || "*#,;".contains($0) }
    }

    /// Finds the contact's name even if only one of the numbers has a country code.
    static func contactName(for number: String, in contacts: [Contact]) -> String? {
        if let exact = contacts.first(where: { $0.number == number }) { return exact.name }
        let names = Set(contacts.filter { isSameNumber($0.number, number) }.map(\.name))
        // If different people match, the number is safer than a wrong name.
        return names.count == 1 ? names.first : nil
    }

    /// Reads lines like `Row: 0 data1=+1 415-555-0123, starred=0, display_name=Sam`.
    /// The name comes last because it can contain commas.
    static func parseContacts(_ output: String) -> [Contact] {
        tidyContacts(output.split(separator: "\n").compactMap { line -> Contact? in
            guard line.hasPrefix("Row: "),
                let numberStart = line.range(of: " data1="),
                let starred = line.range(of: ", starred="),
                let nameStart = line.range(of: ", display_name="),
                numberStart.upperBound <= starred.lowerBound,
                starred.upperBound <= nameStart.lowerBound
            else { return nil }
            return Contact(
                name: String(line[nameStart.upperBound...]),
                number: String(line[numberStart.upperBound..<starred.lowerBound]),
                isFavorite: line[starred.upperBound..<nameStart.lowerBound] == "1")
        })
    }

    /// Removes spaces and dashes from numbers, drops unusable ones and duplicates, and sorts.
    static func tidyContacts(_ contacts: [Contact]) -> [Contact] {
        var seen = Set<String>()
        return contacts.compactMap { contact -> Contact? in
            let number = tidyNumber(contact.number)
            // Contacts synced from several accounts appear more than once.
            guard isValidNumber(number), seen.insert(contact.name + "\n" + number).inserted else { return nil }
            return Contact(name: contact.name, number: number, isFavorite: contact.isFavorite)
        }
        .sorted {
            if $0.isFavorite != $1.isFavorite { return $0.isFavorite }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    // MARK: Running adb

    func connectedDevice() async throws -> String {
        let result = try await run(["devices"])
        guard result.status == 0 else { throw ADBError.commandFailed }
        do {
            return try Self.parseDevice(result.output)
        } catch ADBError.multipleDevices {
            return try await onlyPhone(in: Self.allReady(result.output))
        }
    }

    /// One phone can be listed under its serial and its Wi-Fi address, so ask each one who it is.
    private func onlyPhone(in devices: [String]) async throws -> String {
        var serials = Set<String>()
        for device in devices {
            let serial = try await shell("getprop ro.serialno", on: device)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // Without an answer they could be different phones, and a call must not use the wrong one.
            guard !serial.isEmpty else { throw ADBError.multipleDevices }
            serials.insert(serial)
        }
        guard serials.count == 1, let first = devices.first else { throw ADBError.multipleDevices }
        // Prefer the cable.
        return devices.first { !$0.contains("._adb-tls") && !$0.contains(":") } ?? first
    }

    private func status(on device: String) async throws -> PhoneStatus {
        // Filtered on the phone, so only the lines needed here reach the Mac.
        // "|| true" stops "no match" from counting as a failed command.
        let output = try await shell(
            "dumpsys telephony.registry | grep -E 'mCallState|mPreciseCallState|mCallIncomingNumber' || true", on: device)
        return PhoneStatus(
            callState: Self.parseCallState(output),
            incomingNumber: Self.parseIncomingNumber(output),
            isSecondCall: Self.parseIsSecondCall(output))
    }

    func shell(_ command: String, on device: String) async throws -> String {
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

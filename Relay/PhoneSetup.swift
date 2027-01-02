import Foundation
import Network

/// The things Android only allows through adb: controlling calls and seeing hidden login codes, which are
/// needed once, and moving a call's sound or copied text to the Mac, which is needed after each phone restart. Relay uses adb for nothing else.
enum PhoneSetup {
    private static let paths = ["/opt/homebrew/bin/adb", "/usr/local/bin/adb"]
    /// A separate adb server for Wi-Fi, so this never disturbs one you're using.
    private static let wireless = ["-P", "5038"]

    static func newSecret() -> String {
        var random = SystemRandomNumberGenerator()
        return (0..<4).map { _ in String(format: "%016lx", UInt(random.next() as UInt64)) }.joined()
    }

    /// In the background, so the app never freezes while waiting.
    @concurrent
    static func allowCalls() async throws {
        try allow("MANAGE_ONGOING_CALLS")
    }

    /// Android 15 and later replace notifications that have a login code with a placeholder. False if already allowed.
    @concurrent
    static func allowHiddenCodes() async throws -> Bool {
        let now = try onCable("appops get local.relay.companion RECEIVE_SENSITIVE_NOTIFICATIONS")
        if now.contains("RECEIVE_SENSITIVE_NOTIFICATIONS: allow") { return false }
        try allow("RECEIVE_SENSITIVE_NOTIFICATIONS")
        // Android 17 also holds back some texts with codes. Older versions don't have this one.
        do { try allow("READ_OTP_SMS") } catch RelayError.commandFailed {}
        return true
    }

    /// Whether the phone on the cable is the one at this address.
    @concurrent
    static func isOnCable(address: String) async throws -> Bool {
        try onCable("ip -o addr").split(whereSeparator: \.isWhitespace)
            .contains { $0.prefix { $0 != "/" }.lowercased() == address.lowercased() }
    }

    private static func allow(_ operation: String) throws {
        _ = try onCable("appops set local.relay.companion \(operation) allow")
    }

    private static func onCable(_ command: String) throws -> String {
        // "-d" is the phone on the cable, never one connected over Wi-Fi.
        let result = try run(["-d", "shell", command])
        if result.output.contains("unauthorized") { throw RelayError.cableNotAllowed }
        if result.output.contains("no devices") { throw RelayError.cableMissing }
        // "appops" can report an error and still exit normally.
        guard result.status == 0, !result.output.contains("Error") else { throw RelayError.commandFailed }
        return result.output
    }

    /// Starts AudioHelper on the phone, over the cable or else Wireless debugging. It keeps running
    /// after adb disconnects.
    @concurrent
    static func startSoundHelper(secret: String) async throws {
        try await startHelper("AudioHelper", as: "relay-audio", secret: secret)
    }

    /// The same for CopyHelper. It's separate, so starting it never interrupts a call's sound.
    @concurrent
    static func startCopyHelper(secret: String) async throws {
        try await startHelper("CopyHelper", as: "relay-copy", secret: secret)
    }

    @concurrent
    private static func startHelper(_ helper: String, as name: String, secret: String) async throws {
        // The secret goes in through the input, because other programs can see a command's text.
        let command = "read -r S; A=$(pm path local.relay.companion | head -n 1 | cut -d: -f2);"
            + " [ -n \"$A\" ] || { echo missing; exit 1; };"
            // An earlier one has to be gone first, because both use the same port.
            + " for i in 1 2 3 4 5; do P=$(pidof \(name)) || break; kill -9 $P; sleep 0.2; done;"
            + " RELAY_SECRET=$S CLASSPATH=$A setsid nohup app_process /system/bin --nice-name=\(name)"
            + " local.relay.companion.\(helper) </dev/null >/data/local/tmp/\(name).log 2>&1 & echo started"
        func start(on device: [String]) throws -> Bool {
            let result = try run(device + ["shell", command], input: secret + "\n")
            return result.status == 0 && result.output.contains("started")
        }
        if try start(on: ["-d"]) { return }
        defer { _ = try? run(wireless + ["kill-server"]) }
        for address in await wirelessDebugging() {
            // One phone that doesn't answer shouldn't stop the next from being tried.
            guard let answer = try? run(wireless + ["connect", address]).output else { continue }
            if answer.contains("connected to"), try start(on: wireless + ["-s", address]) { return }
        }
        throw RelayError.soundHelperMissing
    }

    /// Phones on this Wi-Fi with Wireless debugging on. adb only gets in if one has approved this Mac.
    private static func wirelessDebugging() async -> [String] {
        let browser = NWBrowser(for: .bonjour(type: "_adb-tls-connect._tcp", domain: nil), using: .tcp)
        browser.start(queue: .global())
        try? await Task.sleep(for: .seconds(2))
        let found = browser.browseResults.map(\.endpoint)
        browser.cancel()
        var addresses: [String] = []
        for endpoint in found {
            if let address = await address(of: endpoint) { addresses.append(address) }
        }
        return addresses
    }

    /// adb needs a number and port, which macOS only tells once something has connected.
    private static func address(of endpoint: NWEndpoint) async -> String? {
        let parameters = NWParameters.tcp
        (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        let connection = NWConnection(to: endpoint, using: parameters)
        connection.start(queue: .global())
        defer { connection.cancel() }
        for _ in 0..<30 {
            if connection.state == .ready, case .hostPort(let host, let port) = connection.currentPath?.remoteEndpoint {
                // Without the "%en0" at the end.
                return "\(host)".prefix { $0 != "%" } + ":\(port.rawValue)"
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }

    private static func run(_ arguments: [String], input: String = "") throws -> (status: Int32, output: String) {
        guard let path = paths.first(where: FileManager.default.isExecutableFile) else {
            throw RelayError.adbMissing
        }
        let process = Process()
        let pipe = Pipe()
        let finished = DispatchSemaphore(value: 0)
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        // Otherwise adb also connects by itself, and the two attempts hold each other up for seconds.
        process.environment = ProcessInfo.processInfo.environment.merging(["ADB_MDNS_AUTO_CONNECT": "0"]) { $1 }
        let typed = Pipe()
        process.standardInput = typed
        process.standardOutput = pipe
        process.standardError = pipe
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { throw RelayError.commandFailed }
        if !input.isEmpty { try? typed.fileHandleForWriting.write(contentsOf: Data(input.utf8)) }
        try? typed.fileHandleForWriting.close()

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
        let deadline = DispatchTime.now() + 15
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

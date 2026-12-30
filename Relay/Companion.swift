import CryptoKit
import Foundation
import Network
import Observation

/// The secrets shared with one phone: this Mac's token, and the phone's certificate fingerprint.
struct CompanionPairing: Codable, Equatable, Sendable {
    let token: String
    let fingerprint: String
    /// Where the phone was last reached, for networks that block Bonjour.
    var host: String?
}

/// A call reported by the companion app.
struct PhoneCall: Decodable, Equatable, Sendable {
    /// `calling` hasn't been picked up yet.
    enum State: String, Decodable, Sendable { case ringing, calling, active, held }

    let id: String
    let state: State
    let number: String
    /// When it was picked up, in milliseconds. 0 until then.
    var since: Double?
    /// Whether it can be put on hold or resumed right now.
    var canHold: Bool?
}

/// Where the current call's sound goes.
struct CallAudio: Decodable, Equatable, Sendable {
    /// A place the phone can play the call, such as a headset.
    struct Output: Decodable, Equatable, Identifiable, Sendable {
        let id, name, kind: String
        let isCurrent: Bool

        var symbol: String {
            switch kind {
            case "speaker": "speaker.wave.3.fill"
            case "bluetooth": "headphones"
            case "headset": "headphones"
            default: "iphone"
            }
        }
    }

    let speaker, muted, hasSpeaker: Bool
    var outputs: [Output]?
}

struct PhoneInfo: Equatable, Sendable {
    /// In percent, or nil if the phone doesn't know.
    let battery: Int?
    let isCharging: Bool
    /// True while the phone plays the "find my phone" sound.
    let isRinging: Bool
    /// False if the phone has an older companion app, without clipboard and files.
    var canShare = false
}

enum WebLink {
    /// Only ordinary web pages, so a link can never open a file or another app.
    static func parse(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= 2000, !text.contains(where: \.isWhitespace), let url = URL(string: text),
            ["http", "https"].contains(url.scheme?.lowercased()), url.host()?.isEmpty == false
        else { return nil }
        return url
    }
}

extension PhoneStatus {
    init(calls: [PhoneCall]) {
        let states = calls.map(\.state)
        let main = Self.mainCall(in: calls)
        switch main?.state {
        case .ringing: callState = .ringing
        case .calling: callState = .calling
        case .active, .held: callState = .onCall
        case nil: callState = .idle
        }
        incomingNumber = main.flatMap { $0.number.isEmpty ? nil : $0.number }
        isSecondCall = main?.state == .ringing && states.count > 1
    }

    /// The call the menu shows and its buttons act on.
    static func mainCall(in calls: [PhoneCall]) -> PhoneCall? {
        for state in [PhoneCall.State.ringing, .calling, .active, .held] {
            if let call = calls.first(where: { $0.state == state }) { return call }
        }
        return nil
    }
}

/// The encrypted connection to the companion app on the phone, over the local network.
@MainActor @Observable
final class Companion {
    enum State: Equatable { case notPaired, searching, connected }

    private enum Answer {
        case done
        case failed(String)
        case noAnswer
        case dropped
    }

    private(set) var state = State.notPaired
    private(set) var isAllowingCalls = false
    private(set) var setupError: RelayError?
    /// Nil while disconnected, or if the phone doesn't let Relay control calls.
    private(set) var calls: [PhoneCall]?
    /// Nil when there is no call.
    private(set) var audio: CallAudio?
    /// Nil while disconnected.
    private(set) var info: PhoneInfo?
    /// How much of the current file has gone to the phone, from 0 to 1. Nil when none is.
    private(set) var fileProgress: Double?

    @ObservationIgnored var onSnapshot: (NotificationSnapshot) -> Void = { _ in }
    @ObservationIgnored var onApp: (_ app: String, _ name: String, _ icon: Data?) -> Void = { _, _, _ in }
    /// Called when calls change, and when the connection starts or ends.
    @ObservationIgnored var onCalls: () -> Void = {}
    @ObservationIgnored var onInfo: (PhoneInfo) -> Void = { _ in }
    @ObservationIgnored var onLink: (URL) -> Void = { _ in }
    @ObservationIgnored var onClipboard: (String) -> Void = { _ in }
    /// Called with a file from the phone, once it's in Downloads.
    @ObservationIgnored var onFile: (URL) -> Void = { _ in }
    @ObservationIgnored var onFileProblem: (_ name: String, RelayError) -> Void = { _, _ in }
    @ObservationIgnored var downloads = URL.downloadsDirectory
    @ObservationIgnored var onMissedCall: (_ number: String) -> Void = { _ in }
    @ObservationIgnored var onContacts: ([Contact]?) -> Void = { _ in }
    @ObservationIgnored var onTexts: (Result<[TextChat], RelayError>) -> Void = { _ in }
    /// The phone only sends texts while this is on.
    @ObservationIgnored var wantsTexts = false {
        didSet { if wantsTexts != oldValue { reloadTexts() } }
    }
    @ObservationIgnored var chosenApps: Set<String> = [] {
        didSet { if chosenApps != oldValue { sendChosenApps() } }
    }

    @ObservationIgnored private let file: URL
    @ObservationIgnored private var pairing: CompanionPairing?
    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var endpoint: NWEndpoint?
    @ObservationIgnored private var connection: NWConnection?
    /// The port the phone uses unless something else has taken it.
    @ObservationIgnored var usualPort: NWEndpoint.Port = 47110
    @ObservationIgnored private var attempts = 0
    @ObservationIgnored private var pathMonitor: NWPathMonitor?
    @ObservationIgnored private var received = Data()
    @ObservationIgnored private var lastHeard = Date.now
    @ObservationIgnored private var upkeep: Task<Void, Never>?
    @ObservationIgnored private var incoming: IncomingFile?
    @ObservationIgnored private var requests: [String: CheckedContinuation<Answer, Never>] = [:]

    init(file: URL = .applicationSupportDirectory.appending(path: "Relay/companion.json")) {
        self.file = file
        pairing = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(CompanionPairing.self, from: $0) }
    }

    func start() {
        guard pairing != nil else { return }
        state = .searching
        onCalls()
        startBrowser()
        watchNetwork()
        connect()
        upkeep?.cancel()
        upkeep = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                if Task.isCancelled { return }
                keepUp()
            }
        }
    }

    /// Needs the phone on a USB cable, once.
    func allowCalls() {
        guard !isAllowingCalls else { return }
        isAllowingCalls = true
        setupError = nil
        Task {
            do {
                try await USBSetup.allowCalls()
                // The phone looks again at what it may do when the Mac connects.
                disconnect()
                connect()
            } catch {
                setupError = error as? RelayError ?? .commandFailed
            }
            isAllowingCalls = false
        }
    }

    /// Switches to a newly paired phone.
    func adopt(_ new: CompanionPairing) throws {
        try save(new)
        disconnect()
        pairing = new
        endpoint = nil
        setupError = nil
        start()
    }

    /// Checks the connection right away after sleep or a network change, instead of waiting for it to time out.
    func checkConnection() {
        guard pairing != nil else { return }
        guard state == .connected, let current = connection else {
            disconnect()
            return connect()
        }
        let asked = Date.now
        send(["type": "ping"])
        Task {
            try? await Task.sleep(for: .seconds(5))
            guard connection === current, lastHeard < asked else { return }
            disconnect()
            connect()
        }
    }

    private func watchNetwork() {
        guard pathMonitor == nil else { return }
        let monitor = NWPathMonitor()
        var isFirst = true
        monitor.pathUpdateHandler = { [weak self] path in
            MainActor.assumeIsolated {
                // The first one only describes the network Relay started on.
                if !isFirst && path.status == .satisfied { self?.checkConnection() }
                isFirst = false
            }
        }
        monitor.start(queue: .main)
        pathMonitor = monitor
    }

    /// Returns nil if the phone handed the reply to the app, or the reason it couldn't.
    func reply(_ text: String, key: String, conversation: String) async -> String? {
        guard state == .connected else { return "The phone isn't connected." }
        // Without an answer it may still have gone out, so don't invite a blind retry.
        switch await request("reply", ["key": key, "conversation": conversation, "text": text]) {
        case .done: return nil
        case .failed(let problem): return problem
        case .noAnswer: return "The phone didn't confirm it. Check the chat before trying again."
        case .dropped: return "The connection dropped. Check the chat before trying again."
        }
    }

    // MARK: Calls and contacts

    func dial(_ number: String) async throws {
        guard PhoneNumber.isValidNumber(number) else { throw RelayError.invalidNumber }
        try await callRequest("dial", ["number": number])
    }

    func answer() async throws {
        guard let call = ringingCall else { throw RelayError.notRinging }
        try await callRequest("answer", ["call": call.id])
    }

    /// Only ever declines the ringing call, never one you're on.
    func decline() async throws {
        guard let call = ringingCall else { throw RelayError.notRinging }
        try await callRequest("decline", ["call": call.id])
    }

    func hangUp() async throws {
        guard let call = PhoneStatus.mainCall(in: calls ?? []) else { throw RelayError.notOnCall }
        try await callRequest(call.state == .ringing ? "decline" : "hangUp", ["call": call.id])
    }

    func setSpeaker(_ isOn: Bool) async throws { try await callRequest("speaker", ["on": isOn]) }
    func setMuted(_ isOn: Bool) async throws { try await callRequest("mute", ["on": isOn]) }

    func setHold(_ isOn: Bool, call: String) async throws { try await callRequest("hold", ["call": call, "on": isOn]) }
    func setOutput(_ id: String) async throws { try await callRequest("output", ["output": id]) }
    func sendTone(_ key: String, call: String) async throws { try await callRequest("tone", ["call": call, "key": key]) }

    func setRinging(_ isOn: Bool) async throws { try await callRequest("ring", ["on": isOn]) }

    func sendLink(_ text: String) async throws {
        guard let link = WebLink.parse(text) else { throw RelayError.notAWebLink }
        try await callRequest("link", ["link": link.absoluteString])
    }

    func copyToPhone(_ text: String, isSecret: Bool) async throws {
        guard !text.isEmpty else { throw RelayError.nothingToCopy }
        // The phone refuses very long messages by disconnecting.
        guard text.utf8.count <= 100_000 else { throw RelayError.clipboardTooLong }
        try await callRequest("clipboard", ["text": text, "secret": isSecret])
    }

    /// Sends files one after the other, and stops at the first that fails.
    func sendFiles(_ files: [URL]) {
        guard fileProgress == nil, !files.isEmpty else { return }
        fileProgress = 0
        Task {
            for file in files {
                fileProgress = 0
                do { try await sendFile(file) } catch {
                    onFileProblem(file.lastPathComponent, error as? RelayError ?? .fileUnreadable)
                    break
                }
            }
            fileProgress = nil
        }
    }

    private func sendFile(_ url: URL) async throws {
        guard state == .connected else { throw RelayError.phoneNotFound }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let total = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        let id = UUID().uuidString
        try await fileRequest("fileStart", ["file": id, "name": url.lastPathComponent])
        do {
            var size = 0
            while let data = try await Self.read(handle), !data.isEmpty {
                try await fileRequest("fileChunk", ["file": id, "data": data.base64EncodedString()])
                size += data.count
                fileProgress = min(Double(size) / Double(max(total, 1)), 1)
            }
            try await fileRequest("fileEnd", ["file": id, "size": size])
        } catch {
            // The phone then deletes the part it has.
            send(["type": "fileCancel", "file": id])
            throw error
        }
    }

    /// In the background, because a slow disk mustn't delay a call.
    @concurrent
    private static func read(_ handle: FileHandle) async throws -> Data? {
        try handle.read(upToCount: 262_144)
    }

    /// Waits for the phone to save each piece, so calls and messages can pass in between.
    private func fileRequest(_ type: String, _ values: [String: any Sendable]) async throws {
        switch await request(type, values, timeout: 30) {
        case .done: return
        case .failed(let name): throw RelayError(rawValue: name) ?? .fileNotSent
        case .noAnswer, .dropped: throw RelayError.fileNotSent
        }
    }

    func reloadContacts() { send(["type": "contacts"]) }

    func reloadTexts() { send(["type": "texts", "open": wantsTexts]) }

    func sendText(_ text: String, to number: String) async throws {
        guard PhoneNumber.isValidNumber(number) else { throw RelayError.invalidNumber }
        guard state == .connected else { throw RelayError.phoneNotFound }
        // Slower than the other requests, because the phone waits for the network.
        switch await request("sendText", ["number": number, "text": text], timeout: 60) {
        case .done: return
        case .failed(let name): throw RelayError(rawValue: name) ?? .textNotSent
        case .noAnswer, .dropped: throw RelayError.textUnconfirmed
        }
    }

    private var ringingCall: PhoneCall? { calls?.first { $0.state == .ringing } }

    private func callRequest(_ type: String, _ values: [String: any Sendable]) async throws {
        switch await request(type, values) {
        case .done: return
        case .failed(let name): throw RelayError(rawValue: name) ?? .commandFailed
        case .noAnswer, .dropped: throw RelayError.timedOut
        }
    }

    private func request(_ type: String, _ values: [String: any Sendable], timeout: Int = 10) async -> Answer {
        let id = UUID().uuidString
        return await withCheckedContinuation { continuation in
            requests[id] = continuation
            send(values.merging(["type": type, "id": id]) { $1 })
            Task {
                try? await Task.sleep(for: .seconds(timeout))
                finish(id, .noAnswer)
            }
        }
    }

    // MARK: Connection

    private func save(_ pairing: CompanionPairing) throws {
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Only this Mac user may read it, from the moment it's created.
        try? FileManager.default.removeItem(at: file)
        guard FileManager.default.createFile(
            atPath: file.path, contents: try JSONEncoder().encode(pairing),
            attributes: [.posixPermissions: 0o600])
        else { throw RelayError.commandFailed }
    }

    private func rememberHost() {
        guard var pairing, let host = connection?.remoteHost, host != pairing.host else { return }
        pairing.host = host
        self.pairing = pairing
        try? save(pairing)
    }

    private func startBrowser() {
        browser?.cancel()
        let browser = NWBrowser(for: .bonjour(type: "_relay._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated { self?.found(results) }
        }
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            guard case .failed = state else { return }
            MainActor.assumeIsolated {
                // keepUp() starts a new one.
                if let self, self.browser === browser { self.browser = nil }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    private func found(_ results: Set<NWBrowser.Result>) {
        guard let pairing else { return }
        let wanted = "Relay-" + pairing.fingerprint.prefix(8)
        endpoint = results.map(\.endpoint).first {
            if case .service(let name, _, _, _) = $0 { return name.hasPrefix(wanted) }
            return false
        }
        if connection == nil { connect() }
    }

    private func keepUp() {
        if browser == nil { startBrowser() }
        guard connection != nil else { return connect() }
        let silence = Date.now.timeIntervalSince(lastHeard)
        if silence > 45 || (state != .connected && silence > 10) { return disconnect() }
        if state == .connected && silence > 15 { send(["type": "ping"]) }
    }

    private func connect() {
        guard connection == nil, let pairing else { return }
        // Takes turns between what Bonjour found and the last known address, in case one is out of date.
        let known = pairing.host.map { NWEndpoint.hostPort(host: .init($0), port: usualPort) }
        let places = [endpoint, known].compactMap { $0 }
        guard !places.isEmpty else { return }
        let endpoint = places[attempts % places.count]
        attempts += 1
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv13)
        let fingerprint = pairing.fingerprint
        // The certificate is self-made, so what matters is that it's exactly the paired phone's.
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trust, complete in
            let chain = SecTrustCopyCertificateChain(sec_trust_copy_ref(trust).takeRetainedValue()) as? [SecCertificate]
            let hash = chain?.first.map {
                SHA256.hash(data: SecCertificateCopyData($0) as Data).map { String(format: "%02x", $0) }.joined()
            }
            complete(hash == fingerprint)
        }, .main)

        let connection = NWConnection(to: endpoint, using: NWParameters(tls: tls))
        self.connection = connection
        received = Data()
        lastHeard = .now
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            MainActor.assumeIsolated {
                guard let self, let connection, self.connection === connection else { return }
                switch state {
                case .ready:
                    self.send(["type": "auth", "token": pairing.token])
                    self.sendChosenApps()
                    if self.wantsTexts { self.reloadTexts() }
                    self.receive(on: connection)
                // Waiting means it was refused or there's no route. keepUp() tries again in a few seconds.
                case .failed, .cancelled, .waiting: self.disconnect()
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    private func disconnect() {
        let old = connection
        connection = nil
        old?.cancel()
        if pairing != nil { state = .searching }
        for id in Array(requests.keys) { finish(id, .dropped) }
        dropFile()
        audio = nil
        info = nil
        calls = nil
        onCalls()
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isDone, error in
            MainActor.assumeIsolated {
                guard let self, self.connection === connection else { return }
                if let data { self.take(data) }
                if isDone || error != nil || self.received.count > 8_000_000 { return self.disconnect() }
                self.receive(on: connection)
            }
        }
    }

    private func take(_ data: Data) {
        lastHeard = .now
        received.append(data)
        while let end = received.firstIndex(of: UInt8(ascii: "\n")) {
            let line = received[received.startIndex..<end]
            received = Data(received[received.index(after: end)...])
            if let message = try? JSONDecoder().decode(Message.self, from: line) { handle(message) }
        }
    }

    private struct Message: Decodable {
        struct Item: Decodable {
            let app, key, conversation, title, text, when: String
            let canReply, show: Bool
        }
        struct Person: Decodable {
            let name, number: String
            let favorite: Bool
        }
        let type: String
        var allowed, failed: Bool?
        var chats: [TextChat]?
        var calls: [PhoneCall]?
        var audio: CallAudio?
        var number, link, text, file: String?
        var data: Data?
        var size: Int?
        var shares: Bool?
        var battery: Int?
        var charging, ringing: Bool?
        var people: [Person]?
        var apps: [String]?
        var items: [Item]?
        var app, name, icon, id, error: String?
    }

    private func handle(_ message: Message) {
        // The phone only sends anything after accepting this Mac's token.
        if state != .connected {
            state = .connected
            attempts = 0
            rememberHost()
            onCalls()
        }
        switch message.type {
        case "calls":
            calls = message.allowed == true ? message.calls ?? [] : nil
            audio = message.audio
            onCalls()
        case "status":
            let new = PhoneInfo(
                battery: message.battery.flatMap { (0...100).contains($0) ? $0 : nil },
                isCharging: message.charging == true, isRinging: message.ringing == true,
                canShare: message.shares == true)
            info = new
            onInfo(new)
        case "link":
            if let link = message.link.flatMap(WebLink.parse) { onLink(link) }
        case "clipboard":
            guard let id = message.id, let text = message.text, !text.isEmpty else { return }
            onClipboard(text)
            confirm(id)
        case "fileStart", "fileChunk", "fileEnd", "fileCancel":
            takeFile(message)
        case "missed":
            onMissedCall(message.number ?? "")
        case "contacts":
            guard message.allowed == true else { return onContacts(nil) }
            onContacts(PhoneNumber.tidyContacts((message.people ?? []).map {
                Contact(name: $0.name, number: $0.number, isFavorite: $0.favorite)
            }))
        case "texts":
            if message.failed == true {
                onTexts(.failure(.textsUnavailable))
            } else {
                onTexts(message.allowed == true ? .success(message.chats ?? []) : .failure(.textsNotAllowed))
            }
        case "snapshot":
            onSnapshot(NotificationSnapshot(
                apps: Set(message.apps ?? []),
                notifications: (message.items ?? []).map {
                    PhoneNotification(
                        app: $0.app, key: $0.key, title: $0.title, text: $0.text, when: $0.when,
                        conversation: $0.conversation, canReply: $0.canReply, shouldAlert: $0.show)
                }))
        case "app":
            if let app = message.app, let name = message.name {
                onApp(app, name, message.icon.flatMap { Data(base64Encoded: $0) })
            }
        case "done":
            if let id = message.id { finish(id, message.error.map(Answer.failed) ?? .done) }
        default: break
        }
    }

    private func takeFile(_ message: Message) {
        let current = message.file == incoming?.id ? incoming : nil
        if message.type == "fileCancel" {
            if current != nil { dropFile() }
            return
        }
        guard let id = message.id, let file = message.file else { return }
        do {
            switch message.type {
            case "fileStart":
                dropFile()
                incoming = try IncomingFile(id: file, name: message.name ?? "")
            case "fileChunk":
                guard let current, let data = message.data else { throw RelayError.fileNotSaved }
                try current.add(data)
            default:
                guard let current else { throw RelayError.fileNotSaved }
                let part = try current.finish(expected: message.size)
                incoming = nil
                Task {
                    do {
                        let saved = try await IncomingFile.save(part, as: current.name, in: downloads)
                        confirm(id)
                        onFile(saved)
                    } catch { confirm(id, error: .fileNotSaved) }
                }
                return
            }
            confirm(id)
        } catch {
            dropFile()
            confirm(id, error: .fileNotSaved)
        }
    }

    private func dropFile() {
        incoming?.discard()
        incoming = nil
    }

    private func confirm(_ id: String, error: RelayError? = nil) {
        var message = ["type": "done", "id": id]
        message["error"] = error?.rawValue
        send(message)
    }

    private func finish(_ id: String, _ answer: Answer) {
        requests.removeValue(forKey: id)?.resume(returning: answer)
    }

    private func sendChosenApps() {
        send(["type": "choose", "apps": chosenApps.sorted()])
    }

    private func send(_ message: [String: Any]) {
        guard let connection, var data = try? JSONSerialization.data(
            withJSONObject: message, options: .withoutEscapingSlashes) else { return }
        data.append(UInt8(ascii: "\n"))
        connection.send(content: data, completion: .contentProcessed { _ in })
    }
}

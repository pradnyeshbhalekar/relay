import CryptoKit
import Foundation
import Network
import Observation

/// The secrets shared with one phone: this Mac's token, and the phone's certificate fingerprint.
struct CompanionPairing: Codable, Equatable, Sendable {
    let token: String
    let fingerprint: String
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
}

/// Where the current call's sound goes.
struct CallAudio: Decodable, Equatable, Sendable {
    let speaker, muted, hasSpeaker: Bool
}

struct PhoneInfo: Equatable, Sendable {
    /// In percent, or nil if the phone doesn't know.
    let battery: Int?
    let isCharging: Bool
    /// True while the phone plays the "find my phone" sound.
    let isRinging: Bool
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

extension ADBClient {
    /// Pairs through adb, because the phone has already approved this Mac there.
    /// Also lets the companion app see and control calls, which has no switch in Android's settings.
    func pairCompanion() async throws -> CompanionPairing {
        let device = try await connectedDevice()
        let token = SymmetricKey(size: .bits256).withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }
        let output = try await shell(
            "appops set local.relay.companion MANAGE_ONGOING_CALLS allow;"
                + " am broadcast --include-stopped-packages -n local.relay.companion/.PairReceiver --es token \(token)",
            on: device)
        guard let match = output.firstMatch(of: /data="([0-9a-f]{64})"/) else {
            throw ADBError.companionMissing
        }
        return CompanionPairing(token: token, fingerprint: String(match.1))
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
    private(set) var isPairing = false
    private(set) var pairingError: ADBError?
    /// Nil while disconnected, or if the phone doesn't let Relay control calls.
    private(set) var calls: [PhoneCall]?
    /// Nil when there is no call.
    private(set) var audio: CallAudio?
    /// Nil while disconnected.
    private(set) var info: PhoneInfo?
    /// Whether contacts come from the companion app.
    private(set) var hasContacts = false

    @ObservationIgnored var onSnapshot: (NotificationSnapshot) -> Void = { _ in }
    @ObservationIgnored var onApp: (_ app: String, _ name: String, _ icon: Data?) -> Void = { _, _, _ in }
    @ObservationIgnored var onCalls: () -> Void = {}
    @ObservationIgnored var onInfo: (PhoneInfo) -> Void = { _ in }
    @ObservationIgnored var onLink: (URL) -> Void = { _ in }
    @ObservationIgnored var onMissedCall: (_ number: String) -> Void = { _ in }
    @ObservationIgnored var onContacts: ([Contact]) -> Void = { _ in }
    @ObservationIgnored var onTexts: (Result<[TextChat], ADBError>) -> Void = { _ in }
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
    @ObservationIgnored private var received = Data()
    @ObservationIgnored private var lastHeard = Date.now
    @ObservationIgnored private var upkeep: Task<Void, Never>?
    @ObservationIgnored private var requests: [String: CheckedContinuation<Answer, Never>] = [:]

    init(file: URL = .applicationSupportDirectory.appending(path: "Relay/companion.json")) {
        self.file = file
        pairing = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(CompanionPairing.self, from: $0) }
    }

    func start() {
        guard pairing != nil else { return }
        state = .searching
        startBrowser()
        upkeep?.cancel()
        upkeep = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                if Task.isCancelled { return }
                keepUp()
            }
        }
    }

    func pair() {
        guard !isPairing else { return }
        isPairing = true
        pairingError = nil
        Task {
            do {
                let new = try await ADBClient().pairCompanion()
                try save(new)
                disconnect()
                pairing = new
                endpoint = nil
                start()
            } catch {
                pairingError = error as? ADBError ?? .commandFailed
            }
            isPairing = false
        }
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
        guard ADBClient.isValidNumber(number) else { throw ADBError.invalidNumber }
        try await callRequest("dial", ["number": number])
    }

    func answer() async throws {
        guard let call = ringingCall else { throw ADBError.notRinging }
        try await callRequest("answer", ["call": call.id])
    }

    /// Only ever declines the ringing call, never one you're on.
    func decline() async throws {
        guard let call = ringingCall else { throw ADBError.notRinging }
        try await callRequest("decline", ["call": call.id])
    }

    func hangUp() async throws {
        guard let call = PhoneStatus.mainCall(in: calls ?? []) else { throw ADBError.notOnCall }
        try await callRequest(call.state == .ringing ? "decline" : "hangUp", ["call": call.id])
    }

    func setSpeaker(_ isOn: Bool) async throws { try await callRequest("speaker", ["on": isOn]) }
    func setMuted(_ isOn: Bool) async throws { try await callRequest("mute", ["on": isOn]) }

    func setRinging(_ isOn: Bool) async throws { try await callRequest("ring", ["on": isOn]) }

    func sendLink(_ text: String) async throws {
        guard let link = WebLink.parse(text) else { throw ADBError.notAWebLink }
        try await callRequest("link", ["link": link.absoluteString])
    }

    func reloadContacts() { send(["type": "contacts"]) }

    func reloadTexts() { send(["type": "texts", "open": wantsTexts]) }

    func sendText(_ text: String, to number: String) async throws {
        guard ADBClient.isValidNumber(number) else { throw ADBError.invalidNumber }
        guard state == .connected else { throw ADBError.phoneNotFound }
        // Slower than the other requests, because the phone waits for the network.
        switch await request("sendText", ["number": number, "text": text], timeout: 60) {
        case .done: return
        case .failed(let name): throw ADBError(rawValue: name) ?? .textNotSent
        case .noAnswer, .dropped: throw ADBError.textUnconfirmed
        }
    }

    private var ringingCall: PhoneCall? { calls?.first { $0.state == .ringing } }

    private func callRequest(_ type: String, _ values: [String: any Sendable]) async throws {
        switch await request(type, values) {
        case .done: return
        case .failed(let name): throw ADBError(rawValue: name) ?? .commandFailed
        case .noAnswer, .dropped: throw ADBError.timedOut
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
        else { throw ADBError.commandFailed }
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
        guard connection == nil, let endpoint, let pairing else { return }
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
                case .failed, .cancelled: self.disconnect()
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
        hasContacts = false
        audio = nil
        info = nil
        if calls != nil {
            calls = nil
            onCalls()
        }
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
        var number, link: String?
        var battery: Int?
        var charging, ringing: Bool?
        var people: [Person]?
        var apps: [String]?
        var items: [Item]?
        var app, name, icon, id, error: String?
    }

    private func handle(_ message: Message) {
        // The phone only sends anything after accepting this Mac's token.
        if state != .connected { state = .connected }
        switch message.type {
        case "calls":
            calls = message.allowed == true ? message.calls ?? [] : nil
            audio = message.audio
            onCalls()
        case "status":
            let new = PhoneInfo(
                battery: message.battery.flatMap { (0...100).contains($0) ? $0 : nil },
                isCharging: message.charging == true, isRinging: message.ringing == true)
            info = new
            onInfo(new)
        case "link":
            if let link = message.link.flatMap(WebLink.parse) { onLink(link) }
        case "missed":
            onMissedCall(message.number ?? "")
        case "contacts":
            hasContacts = message.allowed == true
            guard hasContacts else { return }
            onContacts(ADBClient.tidyContacts((message.people ?? []).map {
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
                        // The phone has already decided whether this one should alert.
                        importance: $0.show ? "DEFAULT" : "MIN",
                        conversation: $0.conversation, canReply: $0.canReply)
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

    private func finish(_ id: String, _ answer: Answer) {
        requests.removeValue(forKey: id)?.resume(returning: answer)
    }

    private func sendChosenApps() {
        send(["type": "choose", "apps": chosenApps.sorted()])
    }

    private func send(_ message: [String: Any]) {
        guard let connection, var data = try? JSONSerialization.data(withJSONObject: message) else { return }
        data.append(UInt8(ascii: "\n"))
        connection.send(content: data, completion: .contentProcessed { _ in })
    }
}

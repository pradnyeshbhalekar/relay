import CryptoKit
import AppKit
import Foundation
import UniformTypeIdentifiers
import Network
import Observation

/// The secrets shared with one phone: this Mac's token, and the phone's certificate fingerprint.
struct CompanionPairing: Codable, Equatable, Sendable {
    let token: String
    let fingerprint: String
    /// Where the phone was last reached, for networks that block Bonjour.
    var host: String?
    /// What the phone calls itself, such as "Pixel 10a". Decides which picture to show.
    var model: String?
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
    /// True on mobile data, or a hotspot that counts as it.
    var isMetered = false
    /// Whether it lets this Mac see its files. Nil if its app is too old for that.
    var canBrowse: Bool?
    enum DoNotDisturb: String { case on, off, notAllowed }
    /// Nil if its app is too old for that.
    var doNotDisturb: DoNotDisturb?
    /// Came in the same version.
    var canWatchCopies: Bool { doNotDisturb != nil }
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

/// The encrypted connection to the companion app on the phone, over the local network or [OnlineLink].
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
    /// Known from the last connection, so also while the phone is away.
    private(set) var phoneModel: String?
    /// Connected over the internet instead of the home network.
    private(set) var isAway = false
    /// Off until you turn it on in the menu.
    var usesAway = UserDefaults.standard.bool(forKey: "usesAway") {
        didSet {
            guard usesAway != oldValue else { return }
            UserDefaults.standard.set(usesAway, forKey: "usesAway")
            sendDetails()
            guard isAway else { return updateOnline() }
            Task {
                // So the phone still hears that it's off.
                try? await Task.sleep(for: .seconds(1))
                updateOnline()
            }
        }
    }
    /// Nil while disconnected, or if the phone doesn't let Relay control calls.
    private(set) var calls: [PhoneCall]?
    /// Nil when there is no call.
    private(set) var audio: CallAudio?
    /// Nil while disconnected.
    private(set) var info: PhoneInfo?
    /// Files going to the phone, and for a moment after that how it went.
    private(set) var sending: OutgoingFiles?
    /// The latest file from the phone, until it's put away.
    private(set) var receivedFile: ReceivedFile?
    var isSendingFiles: Bool { sending?.stage == .sending }
    @ObservationIgnored private var fileTask: Task<Void, Never>?

    @ObservationIgnored var onSnapshot: (NotificationSnapshot) -> Void = { _ in }
    /// Comes before the notifications that use it.
    @ObservationIgnored var onPicture: (_ id: String, _ picture: Data) -> Void = { _, _ in }
    @ObservationIgnored var onApp: (_ app: String, _ name: String, _ icon: Data?) -> Void = { _, _, _ in }
    /// Called when calls change, and when the connection starts or ends.
    @ObservationIgnored var onCalls: () -> Void = {}
    @ObservationIgnored var onInfo: (PhoneInfo) -> Void = { _ in }
    @ObservationIgnored var onLink: (URL) -> Void = { _ in }
    /// 20 ms of the other person's voice, while the call's sound is on this Mac.
    @ObservationIgnored var onSound: (Data) -> Void = { _ in }
    @ObservationIgnored var onSoundEnded: (_ session: String) -> Void = { _ in }
    @ObservationIgnored var onClipboard: (String) -> Void = { _ in }
    /// Something was copied on the phone, while watched.
    @ObservationIgnored var onCopy: (String) -> Void = { _ in }
    @ObservationIgnored var onCopiesEnded: () -> Void = {}
    /// The phone has connected and told what it can do.
    @ObservationIgnored var onReady: () -> Void = {}
    @ObservationIgnored var onLeft: () -> Void = {}
    @ObservationIgnored var onTouch: (Touchpad.Input) -> Void = { _ in }
    @ObservationIgnored var onTouchEnded: () -> Void = {}
    @ObservationIgnored var touchpad = Touchpad.Status.off { didSet { if touchpad != oldValue { sendDetails() } } }
    /// Called with a file from the phone, once it's in Downloads.
    @ObservationIgnored var onFile: (URL) -> Void = { _ in }
    @ObservationIgnored var onFileProblem: (_ name: String, RelayError) -> Void = { _, _ in }
    @ObservationIgnored var downloads = URL.downloadsDirectory
    @ObservationIgnored var onMissedCall: (_ number: String) -> Void = { _ in }
    /// The phone wants this Mac to start or stop ringing. Returns the reason if it can't.
    @ObservationIgnored var onRingMac: (_ isOn: Bool) -> RelayError? = { _ in .commandFailed }
    @ObservationIgnored var onDisconnected: () -> Void = {}
    enum MacControl: Equatable { case playPause, next, previous, lock, louder, quieter, volume(Int), mute(Bool) }
    /// The phone started or stopped showing the controls for this Mac.
    @ObservationIgnored var onMacWatch: (_ isOn: Bool) -> Void = { _ in }
    /// The phone wants to know what plays, even while the controls aren't on its screen.
    @ObservationIgnored var onMacCard: (_ isOn: Bool) -> Void = { _ in }
    @ObservationIgnored var onMacControl: (MacControl) -> RelayError? = { _ in .commandFailed }
    /// A file this Mac asked for is in Downloads, or nil if it isn't coming.
    @ObservationIgnored var onFetched: (_ fetch: String, URL?) -> Void = { _, _ in }
    /// The phone's latest calls, while wanted. Kept in memory only.
    private(set) var pastCalls: [PastCall] = []
    /// Nil until the phone has answered.
    private(set) var mayReadPastCalls: Bool?
    private(set) var pastCallsFailed = false
    /// Counted, because a new view can appear before the old one is gone.
    @ObservationIgnored var pastCallViewers = 0 {
        didSet {
            guard (pastCallViewers > 0) != (oldValue > 0) else { return }
            send(["type": "callLog", "open": pastCallViewers > 0])
        }
    }
    /// Nil if nothing plays, or nobody's looking.
    private(set) var phoneMedia: PhoneMedia?
    @ObservationIgnored var mediaViewers = 0 {
        didSet {
            guard (mediaViewers > 0) != (oldValue > 0) else { return }
            send(["type": "phoneWatch", "on": mediaViewers > 0])
            if mediaViewers == 0 { phoneMedia = nil }
        }
    }
    struct PictureWishes: Equatable { var screenshots = false, photos = false }
    @ObservationIgnored var pictureWishes = PictureWishes() { didSet { if pictureWishes != oldValue { sendWishes() } } }
    @ObservationIgnored var onNewPicture: (NewPicture) -> Void = { _ in }
    /// For files that are only looked at. Emptied when Relay starts.
    @ObservationIgnored var quietFolder = URL.temporaryDirectory.appending(path: "Relay pictures", directoryHint: .isDirectory)
    @ObservationIgnored private var quietFetches: [String: (URL?) -> Void] = [:]
    @ObservationIgnored private var lists: [String: FileList] = [:]
    @ObservationIgnored private var thumbnails: [String: Data] = [:]
    /// What the phone shows about this Mac. Nothing is sent while this gives nil.
    @ObservationIgnored var macDetails: () -> MacDetails? = { nil }
    /// What the phone doesn't have to send again over mobile data.
    @ObservationIgnored var knownApps: () -> [String] = { [] }
    @ObservationIgnored var hasContacts: () -> Bool = { false }
    @ObservationIgnored var isMacRinging = false {
        didSet { if isMacRinging != oldValue { sendDetails() } }
    }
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
    /// Whether macOS, not the network, is keeping Relay from the phone.
    private(set) var isBlocked = false
    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var endpoint: NWEndpoint?
    @ObservationIgnored private var connection: NWConnection?
    /// The port the phone uses unless something else has taken it.
    @ObservationIgnored var usualPort: NWEndpoint.Port = 47110
    @ObservationIgnored private var attempts: [NWConnection] = []
    @ObservationIgnored private var attemptsBegan = Date.distantPast
    @ObservationIgnored private let online = OnlineLink()
    @ObservationIgnored var onlineServer = { OnlineLink.server }
    @ObservationIgnored private var searchBegan = Date.now
    /// How long to only look at home before also trying the internet, in seconds.
    @ObservationIgnored var homeHeadStart = 6.0
    /// How often to look for the phone at home while connected over the internet, in seconds.
    @ObservationIgnored var homeCheck = 30.0
    @ObservationIgnored private var pathMonitor: NWPathMonitor?
    @ObservationIgnored private var sentDetails: MacDetails?
    @ObservationIgnored private var received = Data()
    @ObservationIgnored private var lastHeard = Date.now
    @ObservationIgnored private var upkeep: Task<Void, Never>?
    @ObservationIgnored private var incoming: [String: IncomingFile] = [:]
    @ObservationIgnored private var requests: [String: CheckedContinuation<Answer, Never>] = [:]

    init(file: URL = .applicationSupportDirectory.appending(path: "Relay/companion.json")) {
        self.file = file
        pairing = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(CompanionPairing.self, from: $0) }
        phoneModel = pairing?.model
        online.onOpen = { [weak self] in
            guard let self, connection == nil else { return }
            attempt($0, isAway: true)
        }
        online.onClosed = { [weak self] in
            guard let self, isAway else { return }
            disconnect()
        }
    }

    func start() {
        guard pairing != nil else { return }
        state = .searching
        searchBegan = .now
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

    /// The phone looks again at what it may do when the Mac connects.
    func reconnect() {
        disconnect()
        connect()
    }

    /// Where the phone is on this network.
    var phoneAddress: String? {
        guard !isAway, let host = connection?.remoteHost else { return nil }
        return String(host.prefix { $0 != "%" }.replacing("::ffff:", with: ""))
    }

    /// Switches to a newly paired phone.
    func adopt(_ new: CompanionPairing) throws {
        try save(new)
        online.stop()
        disconnect()
        pairing = new
        phoneModel = new.model
        endpoint = nil
        start()
    }

    /// Checks the connection right away after sleep or a network change, instead of waiting for it to time out.
    func checkConnection() {
        guard pairing != nil else { return }
        online.check()
        guard state == .connected, let current = connection else {
            // Several network changes can come at once, and shouldn't keep cutting off a new attempt.
            guard attempts.isEmpty || Date.now.timeIntervalSince(attemptsBegan) > 2 else { return }
            disconnect()
            return connect()
        }
        lookForHome()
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

    func startSound(_ session: String) async throws {
        guard !isAway else { throw RelayError.homeOnly }
        try await callRequest("soundStart", ["session": session])
    }
    func stopSound(_ session: String) { send(["type": "soundStop", "session": session]) }
    func saveSoundSecret(_ secret: String) async throws { try await callRequest("soundSecret", ["secret": secret]) }
    func sendSound(_ piece: Data) { send(["type": "sound", "data": piece.base64EncodedString()]) }

    func watchCopies(_ isOn: Bool) async throws { try await callRequest("watchCopies", ["on": isOn]) }
    func saveCopySecret(_ secret: String) async throws { try await callRequest("copySecret", ["secret": secret]) }
    func setDoNotDisturb(_ isOn: Bool) async throws { try await callRequest("dnd", ["on": isOn]) }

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

    /// Sends files one after the other, and stops at the first that fails. More can be added on the way.
    func sendFiles(_ files: [URL]) {
        guard !files.isEmpty else { return }
        if isSendingFiles {
            sending?.files += files
            return
        }
        sending = OutgoingFiles(files: files)
        fileTask = Task {
            while let current = sending, current.index < current.files.count {
                let file = current.files[current.index]
                sending?.progress = 0
                do { try await sendFile(file) } catch {
                    // Cancelled, so there's nothing to report.
                    guard !Task.isCancelled else { return }
                    let problem = error as? RelayError ?? .fileUnreadable
                    sending?.stage = .failed(problem.message)
                    onFileProblem(file.lastPathComponent, problem)
                    return
                }
                guard !Task.isCancelled else { return }
                sending?.index += 1
            }
            sending?.stage = .done
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { sending = nil }
        }
    }

    /// Stops sending, or puts away how it went.
    func cancelFiles() {
        fileTask?.cancel()
        sending = nil
    }

    func retryFiles() {
        guard let files = sending?.remaining, !isSendingFiles else { return }
        cancelFiles()
        sendFiles(files)
    }

    func dismissReceived() { receivedFile = nil }

    private func sendFile(_ url: URL) async throws {
        guard state == .connected else { throw RelayError.phoneNotFound }
        guard !isAway else { throw RelayError.homeOnly }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let total = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        let id = UUID().uuidString
        try await fileRequest("fileStart", ["file": id, "name": url.lastPathComponent])
        do {
            var size = 0
            while let data = try await Self.read(handle), !data.isEmpty {
                try Task.checkCancellation()
                try await fileRequest("fileChunk", ["file": id, "data": data.base64EncodedString()])
                size += data.count
                // Cancelling may have started another one by now.
                try Task.checkCancellation()
                sending?.progress = min(Double(size) / Double(max(total, 1)), 1)
            }
            try await fileRequest("fileEnd", ["file": id, "size": size, "copy": Copied.isPhoto(url)])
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

    // MARK: The phone's files

    private struct FileList: Decodable {
        struct Item: Decodable {
            let name: String
            let folder: Bool
            let size, modified: Double
        }
        let id: String
        let items: [Item]
        var more: Bool?
    }

    func listFiles(_ path: String) async throws -> (items: [PhoneFile], hasMore: Bool) {
        let id = UUID().uuidString
        defer { lists[id] = nil }
        try await ask("files", ["path": path], id: id)
        guard let list = lists[id] else { throw RelayError.folderUnreadable }
        let items = list.items.map {
            PhoneFile(path: path.isEmpty ? $0.name : path + "/" + $0.name, name: $0.name, isFolder: $0.folder,
                size: Int(min(max($0.size, 0), 1e15)), modified: Date(timeIntervalSince1970: $0.modified / 1000))
        }
        return (items, list.more == true)
    }

    func thumbnail(_ path: String) async throws -> Data? {
        let id = UUID().uuidString
        defer { thumbnails[id] = nil }
        try await ask("thumbnail", ["path": path], id: id)
        return thumbnails[id]
    }

    /// The phone sends it like any other file, and onFetched tells when it's here.
    /// With `quietly`, it goes in quietFolder instead, isn't shown as received, and only that is told.
    func fetchFile(_ path: String, as fetch: String, quietly: ((URL?) -> Void)? = nil) async throws {
        let isQuiet = quietly != nil
        quietFetches[fetch] = quietly
        do {
            try await ask("fetchFile", ["path": path, "fetch": fetch, "quiet": isQuiet], id: UUID().uuidString)
        } catch {
            quietFetches[fetch] = nil
            throw error
        }
    }

    func discardQuiet(_ file: URL) { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

    func cancelFetch(_ fetch: String) { send(["type": "fetchCancel", "fetch": fetch]) }

    private func endFetch(_ fetch: String, _ file: URL?) {
        if let quietly = quietFetches.removeValue(forKey: fetch) { quietly(file) } else { onFetched(fetch, file) }
    }

    private func sendWishes() {
        send(["type": "watchPictures", "screenshots": pictureWishes.screenshots, "photos": pictureWishes.photos])
    }

    func controlPhoneMedia(_ action: String) {
        // The phone's answer is what it plays next.
        Task { _ = await request("phoneControl", ["action": action]) }
    }

    private func ask(_ type: String, _ values: [String: any Sendable], id: String) async throws {
        guard state == .connected else { throw RelayError.phoneNotFound }
        guard !isAway else { throw RelayError.homeOnly }
        switch await request(type, values, timeout: 20, id: id) {
        case .done: return
        case .failed(let name): throw RelayError(rawValue: name) ?? .commandFailed
        case .noAnswer, .dropped: throw RelayError.timedOut
        }
    }

    func sendMedia(_ media: MacMedia) {
        send([
            "type": "macMedia", "volume": media.volume ?? NSNull(), "muted": media.isMuted,
            "title": media.title ?? NSNull(), "artist": media.artist ?? NSNull(), "playing": media.isPlaying ?? NSNull(),
        ])
    }

    /// The phone keeps one, and only shows it with this title.
    func sendCover(_ data: Data, of title: String) {
        send(["type": "macCover", "title": title, "data": data.base64EncodedString()])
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

    private func request(
        _ type: String, _ values: [String: any Sendable], timeout: Int = 10, id: String = UUID().uuidString
    ) async -> Answer {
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

    /// The phone's own word is better than the address it was reached at, which can be a temporary one.
    private func remember(home: String?, model: String?) {
        guard var pairing else { return }
        if let home, IPv4Address(home) != nil {
            pairing.host = home
        } else if !isAway, let host = connection?.remoteHost {
            pairing.host = host
        }
        // An older phone app doesn't say.
        if let model = model.map({ String($0.prefix(60)) }), !model.isEmpty { pairing.model = model }
        phoneModel = pairing.model
        guard pairing != self.pairing else { return }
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
        let old = endpoint
        endpoint = results.map(\.endpoint).first {
            if case .service(let name, _, _, _) = $0 { return name.hasPrefix(wanted) }
            return false
        }
        guard let endpoint else { return }
        if isAway {
            lookForHome()
        } else if connection == nil {
            if attempts.isEmpty { connect() } else if endpoint != old { attempt(endpoint, isAway: false) }
        }
    }

    private func keepUp() {
        if browser == nil { startBrowser() }
        if !attempts.isEmpty && Date.now.timeIntervalSince(attemptsBegan) > 10 { stopAttempts() }
        updateOnline()
        guard connection != nil else { return connect() }
        let silence = Date.now.timeIntervalSince(lastHeard)
        // Each question wakes the phone's mobile data. Over the internet, OnlineLink notices most problems itself.
        if silence > (isAway ? 930 : 25) || (state != .connected && silence > 10) {
            disconnect()
            return connect()
        }
        if state == .connected && silence > (isAway ? 900 : 10) { send(["type": "ping"]) }
        if macDetails() != sentDetails { sendDetails() }
        if isAway && Date.now.timeIntervalSince(attemptsBegan) > homeCheck { lookForHome() }
    }

    /// Tries every place the phone could be at once, because any of them can be out of date and slow to fail.
    private func connect() {
        guard connection == nil, attempts.isEmpty, pairing != nil else { return }
        attemptsBegan = .now
        attemptHome()
    }

    /// Only used while the phone can't be found at home.
    private func updateOnline() {
        guard usesAway, let pairing, let server = onlineServer(), isAway || state == .searching else {
            return online.stop()
        }
        if isAway || Date.now.timeIntervalSince(searchBegan) > homeHeadStart {
            online.start(server: server, key: OnlineLink.key(token: pairing.token))
        }
    }

    private func place(_ host: String) -> NWEndpoint { .hostPort(host: .init(host), port: usualPort) }

    private func attemptHome() {
        for home in [endpoint, pairing?.host.map(place)].compactMap({ $0 }) { attempt(home, isAway: false) }
    }

    /// Switches back to the home network when the phone is there. Never in the middle of something.
    private func lookForHome() {
        guard isAway, attempts.isEmpty, isIdle else { return }
        attemptsBegan = .now
        attemptHome()
    }

    private var isIdle: Bool {
        calls?.isEmpty != false && !isSendingFiles && incoming.isEmpty && requests.isEmpty && !isMacRinging
    }

    private func stopAttempts() {
        let old = attempts
        attempts = []
        old.forEach { $0.cancel() }
    }

    private func attempt(_ endpoint: NWEndpoint, isAway: Bool) {
        guard let pairing else { return }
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

        // Call sound is many small messages that mustn't wait for each other.
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let new = NWConnection(to: endpoint, using: NWParameters(tls: tls, tcp: tcp))
        attempts.append(new)
        new.stateUpdateHandler = { [weak self, weak new] state in
            MainActor.assumeIsolated {
                guard let self, let new else { return }
                let isAttempt = self.attempts.contains { $0 === new }
                switch state {
                case .ready:
                    if isAttempt { self.use(new, isAway: isAway) }
                // Waiting means it was refused or there's no route. keepUp() tries again in a few seconds.
                case .failed, .cancelled, .waiting:
                    if isAttempt {
                        if new.currentPath?.unsatisfiedReason == .localNetworkDenied { self.isBlocked = true }
                        self.attempts.removeAll { $0 === new }
                        new.cancel()
                    } else if self.connection === new {
                        self.disconnect()
                    }
                default: break
                }
            }
        }
        new.start(queue: .main)
    }

    /// The first to answer wins. It has already proved it's the paired phone.
    private func use(_ new: NWConnection, isAway: Bool) {
        attempts.removeAll { $0 === new }
        stopAttempts()
        if connection != nil {
            // Something may have started since lookForHome().
            guard isIdle else { return new.cancel() }
            disconnect()
        }
        guard let pairing else { return new.cancel() }
        connection = new
        isBlocked = false
        self.isAway = isAway
        if !isAway { online.stop() }
        received = Data()
        lastHeard = .now
        var auth: [String: Any] = ["type": "auth", "token": pairing.token]
        if isAway { auth["knows"] = ["apps": knownApps(), "contacts": hasContacts()] as [String: Any] }
        send(auth)
        sendChosenApps()
        sendDetails()
        if wantsTexts { reloadTexts() }
        if pastCallViewers > 0 { send(["type": "callLog", "open": true]) }
        if mediaViewers > 0 { send(["type": "phoneWatch", "on": true]) }
        if pictureWishes != PictureWishes() { sendWishes() }
        receive(on: new)
    }

    private func disconnect() {
        stopAttempts()
        let old = connection
        connection = nil
        old?.cancel()
        isAway = false
        if state == .connected { searchBegan = .now }
        if pairing != nil { state = .searching }
        for id in Array(requests.keys) { finish(id, .dropped) }
        for file in Array(incoming.keys) { dropFile(file) }
        audio = nil
        info = nil
        calls = nil
        pastCalls = []
        mayReadPastCalls = nil
        pastCallsFailed = false
        phoneMedia = nil
        for fetch in Array(quietFetches.keys) { endFetch(fetch, nil) }
        onCalls()
        onDisconnected()
        onLeft()
        onTouchEnded()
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
            if let message = try? JSONDecoder().decode(Message.self, from: line) {
                handle(message)
            } else if let list = try? JSONDecoder().decode(FileList.self, from: line), requests[list.id] != nil {
                lists[list.id] = list
            }
        }
    }

    private struct Message: Decodable {
        struct Item: Decodable {
            let app, key, conversation, title, text, when: String
            let canReply, show: Bool
            var longText, picture: String?
            var hidden: Bool?
        }
        struct Person: Decodable {
            let name, number: String
            let favorite: Bool
        }
        let type: String
        var allowed, failed, certain: Bool?
        var chats: [TextChat]?
        var calls: [PhoneCall]?
        var audio: CallAudio?
        var number, link, text, file: String?
        var data: Data?
        var size: Int?
        var shares, metered: Bool?
        var home, model: String?
        var session: String?
        var battery: Int?
        var charging, ringing, on: Bool?
        var people: [Person]?
        var apps: [String]?
        var items: [Item]?
        var app, name, icon, id, error: String?
        var fetch, action: String?
        var files, open, auto: Bool?
        var dnd: String?
        var value: Value?
        var entries: [PastCall]?
        var title, artist, path, kind: String?
        var playing: Bool?
        var art: Data?
        var x, y: Double?

        var touch: Touchpad.Input? {
            // Far more than a finger can do at once.
            let x = min(max(x ?? 0, -2000), 2000), y = min(max(y ?? 0, -2000), 2000)
            switch (type, action) {
            case ("touch", "move"): return .move(x, y)
            case ("touch", "scroll"): return .scroll(x, y)
            case ("touch", "click"): return .click
            case ("touch", "rightClick"): return .rightClick
            case ("touch", "down"): return .down
            case ("touch", "up"): return .up
            case ("touch", "end"): return .end
            case ("type", _): return text.flatMap { $0.count <= 1000 ? .type($0) : nil }
            case ("key", let name?): return Touchpad.Input.Key(rawValue: name).map { .key($0) }
            default: return nil
            }
        }

        /// A level, or on and off.
        enum Value: Decodable {
            case number(Double), isOn(Bool)
            init(from decoder: any Decoder) throws {
                let value = try decoder.singleValueContainer()
                if let isOn = try? value.decode(Bool.self) { self = .isOn(isOn) } else { self = .number(try value.decode(Double.self)) }
            }
        }

        var control: MacControl? {
            switch (action, value) {
            case ("playPause", _): .playPause
            case ("next", _): .next
            case ("previous", _): .previous
            case ("lock", _): .lock
            case ("louder", _): .louder
            case ("quieter", _): .quieter
            case ("volume", .number(let level)): .volume(Int(min(max(level, 0), 100)))
            case ("mute", .isOn(let isOn)): .mute(isOn)
            default: nil
            }
        }
    }

    private func handle(_ message: Message) {
        // The phone only sends anything after accepting this Mac's token.
        if state != .connected {
            state = .connected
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
                canShare: message.shares == true,
                isMetered: message.metered == true, canBrowse: message.files,
                doNotDisturb: message.dnd.map { PhoneInfo.DoNotDisturb(rawValue: $0) ?? .notAllowed })
            remember(home: message.home, model: message.model)
            let isFirst = info == nil
            info = new
            onInfo(new)
            if isFirst { onReady() }
        case "link":
            if let link = message.link.flatMap(WebLink.parse) { onLink(link) }
        case "sound":
            if let data = message.data { onSound(data) }
        case "soundEnded":
            onSoundEnded(message.session ?? "")
        case "clipboard":
            guard let id = message.id, let text = message.text, !text.isEmpty else { return }
            if message.auto == true { onCopy(text) } else { onClipboard(text) }
            confirm(id)
        case "copiesEnded": onCopiesEnded()
        case "fileStart", "fileChunk", "fileEnd", "fileCancel":
            takeFile(message)
        case "callLog":
            guard pastCallViewers > 0 else { break }
            mayReadPastCalls = message.allowed == true
            pastCallsFailed = message.failed == true
            pastCalls = message.allowed == true ? message.entries ?? [] : []
        case "phoneMedia":
            guard mediaViewers > 0 else { break }
            phoneMedia = message.title.map {
                PhoneMedia(title: $0, artist: message.artist, app: message.app, isPlaying: message.playing == true, art: message.art)
            }
        case "newPicture":
            if let path = message.path, !isAway {
                // Android can't always make a small version.
                let preview = message.data.flatMap(NSImage.init(data:)) ?? NSWorkspace.shared.icon(for: .image)
                onNewPicture(NewPicture(path: path, name: IncomingFile.safeName(message.name ?? ""),
                    isScreenshot: message.kind == "screenshot", preview: preview))
            }
        // One with something in it has its own kind of items, and is taken before this.
        case "fileList":
            if let id = message.id, requests[id] != nil { lists[id] = FileList(id: id, items: []) }
        case "touch", "type", "key":
            if !isAway, let touch = message.touch { onTouch(touch) }
        case "macWatch": onMacWatch(message.on == true)
        case "macCard": onMacCard(message.on == true)
        case "macControl":
            if let id = message.id { confirm(id, error: message.control.map(onMacControl) ?? .commandFailed) }
        case "thumbnail":
            if let id = message.id, requests[id] != nil { thumbnails[id] = message.data }
        case "ringMac":
            if let id = message.id { confirm(id, error: onRingMac(message.on == true)) }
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
                        conversation: $0.conversation, canReply: $0.canReply, shouldAlert: $0.show,
                        longText: $0.longText ?? "",
                        isHidden: $0.hidden == true || $0.text == "Sensitive notification content hidden",
                        picture: $0.picture)
                },
                isCertain: message.certain == true))
        case "picture":
            if let id = message.id, let data = message.icon.flatMap({ Data(base64Encoded: $0) }) { onPicture(id, data) }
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
        guard let file = message.file else { return }
        if message.type == "fileCancel" { return dropFile(file) }
        guard let id = message.id else { return }
        let current = incoming[file]
        do {
            switch message.type {
            case "fileStart":
                dropFile(file)
                guard incoming.count < 16 else { throw RelayError.fileNotSaved }
                let new = try IncomingFile(id: file, name: message.name ?? "")
                new.total = message.size.flatMap { $0 > 0 ? $0 : nil }
                new.fetch = message.fetch
                incoming[file] = new
                if message.fetch.flatMap({ quietFetches[$0] }) == nil {
                    receivedFile = ReceivedFile(id: file, name: new.name, progress: new.total.map { _ in 0 })
                }
            case "fileChunk":
                guard let current, let data = message.data else { throw RelayError.fileNotSaved }
                try current.add(data)
                if let total = current.total, receivedFile?.id == file {
                    receivedFile?.progress = min(Double(current.size) / Double(total), 1)
                }
            default:
                guard let current else { throw RelayError.fileNotSaved }
                let part = try current.finish(expected: message.size)
                incoming[file] = nil
                let isQuiet = current.fetch.flatMap { quietFetches[$0] } != nil
                Task {
                    do {
                        // Each in a folder of its own, so that it keeps its name.
                        let folder = isQuiet ? quietFolder.appending(path: UUID().uuidString, directoryHint: .isDirectory) : downloads
                        if isQuiet {
                            try? FileManager.default.createDirectory(
                                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                        }
                        let saved = try await IncomingFile.save(part, as: current.name, in: folder)
                        confirm(id)
                        if receivedFile?.id == file { receivedFile?.url = saved }
                        // You're waiting for one you asked for, so it needs no notification.
                        if let fetch = current.fetch { endFetch(fetch, saved) } else { onFile(saved) }
                    } catch {
                        if receivedFile?.id == file { receivedFile = nil }
                        confirm(id, error: .fileNotSaved)
                        if let fetch = current.fetch { endFetch(fetch, nil) }
                    }
                }
                return
            }
            confirm(id)
        } catch {
            dropFile(file)
            confirm(id, error: .fileNotSaved)
        }
    }

    private func dropFile(_ file: String) {
        guard let dropped = incoming.removeValue(forKey: file) else { return }
        if receivedFile?.id == file { receivedFile = nil }
        dropped.discard()
        if let fetch = dropped.fetch { endFetch(fetch, nil) }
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

    private func sendDetails() {
        guard connection != nil, let details = macDetails() else { return }
        sentDetails = details
        send([
            "type": "mac", "name": details.name, "battery": details.battery ?? NSNull(),
            "charging": details.isCharging, "canRing": true, "controls": true, "card": true, "touchpad": touchpad.rawValue, "ringing": isMacRinging,
            "online": usesAway ? onlineServer()?.absoluteString ?? "" : "",
        ])
    }

    private func send(_ message: [String: Any]) {
        guard let connection, var data = try? JSONSerialization.data(
            withJSONObject: message, options: .withoutEscapingSlashes) else { return }
        data.append(UInt8(ascii: "\n"))
        connection.send(content: data, completion: .contentProcessed { _ in })
    }
}

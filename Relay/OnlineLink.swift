import CryptoKit
import Foundation
import Network

/// Reaches the phone over the internet when it isn't on this network. Both connect to a small server that
/// joins them, and Relay's usual encrypted connection runs through it, so the server can't read anything.
/// The rest of Relay connects to a port on this Mac, which leads to the phone.
@MainActor
final class OnlineLink {
    /// The address isn't secret. `defaults write local.relay.Relay onlineServer` changes it, for testing.
    static var server: URL? {
        UserDefaults.standard.string(forKey: "onlineServer").flatMap(URL.init) ?? URL(string: usualServer)
    }
    private static let usualServer = "wss://relay-online.pradnyeshbhalekar2.workers.dev/v1/link"

    /// Made from the pairing, so both sides know it without having to agree on one. The phone only keeps
    /// a hash of the token, so that's what this starts from.
    static func key(token: String) -> String {
        let hash = hex(SHA256.hash(data: Data(token.utf8)))
        return hex(HMAC<SHA256>.authenticationCode(
            for: Data("relay online 1".utf8), using: SymmetricKey(data: Data(hash.utf8))))
    }

    private static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// The phone is there, and can be reached at this place.
    var onOpen: (NWEndpoint) -> Void = { _ in }
    var onClosed: () -> Void = {}

    private var run: Task<Void, Never>?
    private var target: (server: URL, key: String)?
    private var socket: URLSessionWebSocketTask?
    private var lastHeard = ContinuousClock.now
    private var session: UInt8?
    private var listener: NWListener?
    private var pipe: NWConnection?

    func start(server: URL, key: String) {
        if let target, target == (server, key), run != nil { return }
        stop()
        target = (server, key)
        run = Task { await keepConnected(server, key) }
    }

    func stop() {
        run?.cancel()
        run = nil
        target = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        endSession()
    }

    /// After sleep or a network change. Starts over unless the server answers soon.
    func check() {
        guard let target, let socket else {
            // It may be waiting to try again.
            if let target { stop(); start(server: target.server, key: target.key) }
            return
        }
        let asked = ContinuousClock.now
        socket.send(.string("ping")) { _ in }
        Task {
            try? await Task.sleep(for: .seconds(5))
            guard self.socket === socket, lastHeard < asked else { return }
            stop()
            start(server: target.server, key: target.key)
        }
    }

    private func keepConnected(_ server: URL, _ key: String) async {
        var request = URLRequest(url: server)
        request.setValue(key, forHTTPHeaderField: "Relay-Key")
        request.setValue("mac", forHTTPHeaderField: "Relay-Role")
        var delay = 5.0
        while !Task.isCancelled {
            let socket = URLSession.shared.webSocketTask(with: request)
            self.socket = socket
            lastHeard = .now
            socket.resume()
            let pings = Task { [weak self] in
                while true {
                    try await Task.sleep(for: .seconds(60))
                    guard let self, self.socket === socket else { return }
                    if ContinuousClock.now - lastHeard > .seconds(150) { return socket.cancel() }
                    try await socket.send(.string("ping"))
                }
            }
            do {
                while true {
                    let message = try await socket.receive()
                    guard self.socket === socket else { break }
                    lastHeard = .now
                    delay = 5
                    await take(message)
                }
            } catch {}
            pings.cancel()
            socket.cancel()
            guard self.socket === socket, !Task.isCancelled else { return }
            self.socket = nil
            endSession()
            try? await Task.sleep(for: .seconds(delay))
            delay = min(delay * 2, 300)
        }
    }

    private func take(_ message: URLSessionWebSocketTask.Message) async {
        switch message {
        case .string(let text):
            if text == "closed" {
                endSession()
            } else if text.hasPrefix("open:"), let number = UInt8(text.dropFirst(5)) {
                endSession()
                session = number
                listen(number)
            }
        case .data(let data):
            guard let pipe, data.first == session else { return }
            // Waits until it's passed on, so a slow reader can't fill up the memory.
            await withCheckedContinuation { done in
                pipe.send(content: data.dropFirst(), completion: .contentProcessed { _ in done.resume() })
            }
        @unknown default: break
        }
    }

    private func endSession() {
        guard session != nil else { return }
        session = nil
        listener?.cancel()
        listener = nil
        pipe?.cancel()
        pipe = nil
        onClosed()
    }

    /// Only for programs on this Mac. Whoever connects still needs the pairing to get anywhere.
    private func listen(_ number: UInt8) {
        let only = NWParameters.tcp
        only.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        guard let listener = try? NWListener(using: only) else { return }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            MainActor.assumeIsolated {
                guard let self, let listener, self.listener === listener, state == .ready, let port = listener.port
                else { return }
                self.onOpen(.hostPort(host: .ipv4(.loopback), port: port))
            }
        }
        listener.newConnectionHandler = { [weak self] new in
            MainActor.assumeIsolated {
                guard let self, self.session == number, self.pipe == nil else { return new.cancel() }
                self.pipe = new
                new.start(queue: .main)
                self.read(new, number)
            }
        }
        listener.start(queue: .main)
    }

    private func read(_ pipe: NWConnection, _ number: UInt8) {
        pipe.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isDone, error in
            MainActor.assumeIsolated {
                guard let self, self.pipe === pipe, let socket = self.socket else { return }
                Task {
                    if let data { try? await socket.send(.data(Data([number]) + data)) }
                    guard self.pipe === pipe else { return }
                    if isDone || error != nil { self.startOver(number) } else { self.read(pipe, number) }
                }
            }
        }
    }

    /// Relay's own connection ended, and each session only carries one.
    private func startOver(_ number: UInt8) {
        Task {
            // A pause, in case it ends again right away.
            try? await Task.sleep(for: .seconds(5))
            guard session == number else { return }
            try? await socket?.send(.string("reset"))
        }
    }
}

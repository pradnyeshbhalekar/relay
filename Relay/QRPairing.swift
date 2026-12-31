import AppKit
import CoreImage.CIFilterBuiltins
import CryptoKit
import Network
import Observation
import SwiftUI

/// Waits for the phone to scan a code. The code holds a one-time secret, which itself never crosses
/// the network: each side only proves that it knows it.
@MainActor @Observable
final class QRPairing {
    enum State: Equatable { case starting, waiting(code: String), paired, noNetwork, failed }

    private(set) var state = State.starting

    @ObservationIgnored private let token = SymmetricKey(size: .bits256)
        .withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var connections: [NWConnection] = []
    @ObservationIgnored private let addresses: [String]
    @ObservationIgnored private let onPaired: (CompanionPairing) throws -> Void

    init(addresses: [String] = QRPairing.localAddresses(), onPaired: @escaping (CompanionPairing) throws -> Void) {
        self.addresses = addresses
        self.onPaired = onPaired
    }

    func start() {
        guard !addresses.isEmpty else { return state = .noNetwork }
        guard let listener = try? NWListener(using: .tcp) else { return state = .failed }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self] new in
            MainActor.assumeIsolated {
                guard let self, let listener = self.listener else { return }
                switch new {
                case .ready:
                    guard let port = listener.port else { return }
                    self.state = .waiting(
                        code: "relay-pair:1:\(self.token):\(port.rawValue):\(self.addresses.joined(separator: ","))")
                case .failed:
                    self.stop()
                    self.state = .failed
                default: break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.serve(connection) }
        }
        listener.start(queue: .main)
    }

    /// The code stops working from here on.
    func stop() {
        listener?.cancel()
        listener = nil
        connections.forEach { $0.cancel() }
        connections = []
    }

    static func proof(_ message: String, token: String) -> String {
        HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: SymmetricKey(data: Data(token.utf8)))
            .map { String(format: "%02x", $0) }.joined()
    }

    private func serve(_ connection: NWConnection) {
        guard connections.count < 8 else { return connection.cancel() }
        connections.append(connection)
        connection.start(queue: .main)
        read(connection, Data())
        Task {
            try? await Task.sleep(for: .seconds(10))
            // Unless it's the phone that just paired, which stop() leaves to finish.
            close(connection)
        }
    }

    private func close(_ connection: NWConnection) {
        connection.cancel()
        connections.removeAll { $0 === connection }
    }

    private func read(_ connection: NWConnection, _ earlier: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] data, _, isDone, error in
            MainActor.assumeIsolated {
                guard let self, self.listener != nil else { return }
                let all = earlier + (data ?? Data())
                if let end = all.firstIndex(of: UInt8(ascii: "\n")) {
                    self.take(all[..<end], from: connection)
                } else if isDone || error != nil || all.count > 1024 {
                    self.close(connection)
                } else {
                    self.read(connection, all)
                }
            }
        }
    }

    /// The phone sends "fingerprint proof", so nobody can swap in their own fingerprint.
    private func take(_ line: Data, from connection: NWConnection) {
        let parts = String(decoding: line, as: UTF8.self).split(separator: " ").map(String.init)
        guard parts.count == 2, parts[0].wholeMatch(of: /[0-9a-f]{64}/) != nil,
            parts[1] == Self.proof("phone " + parts[0], token: token)
        else { return close(connection) }
        var pairing = CompanionPairing(token: token, fingerprint: parts[0])
        pairing.host = connection.remoteHost
        do { try onPaired(pairing) } catch {
            stop()
            return state = .failed
        }
        // Kept open until the answer has gone out.
        connections.removeAll { $0 === connection }
        let answer = Self.proof("mac " + parts[0], token: token) + "\n"
        connection.send(content: Data(answer.utf8), completion: .contentProcessed { _ in })
        stop()
        state = .paired
    }

    /// This Mac's addresses on the networks a phone could share with it.
    nonisolated static func localAddresses() -> [String] {
        // Wi-Fi, Ethernet and Internet Sharing, but not VPNs.
        addresses(on: ["en", "bridge"])
    }

    nonisolated static func addresses(on networks: [String]) -> [String] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        var found: [(name: String, address: String)] = []
        for item in sequence(first: first, next: { $0?.pointee.ifa_next }) {
            guard let entry = item?.pointee, let address = entry.ifa_addr,
                address.pointee.sa_family == UInt8(AF_INET), Int32(entry.ifa_flags) & IFF_UP != 0
            else { continue }
            let name = String(cString: entry.ifa_name)
            guard networks.contains(where: name.hasPrefix) else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count),
                nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let value = String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            // 169.254 means the network never gave this Mac an address.
            if !value.hasPrefix("169.254.") { found.append((name, value)) }
        }
        return found.sorted { $0.name < $1.name }.map(\.address)
    }
}

extension NWConnection {
    /// The other side's address, for finding it again later.
    var remoteHost: String? {
        guard case .hostPort(let host, _) = currentPath?.remoteEndpoint ?? endpoint else { return nil }
        return "\(host)"
    }
}

/// The window with the code. It closes by itself once the phone has paired.
@MainActor
final class PairingWindow: NSObject, NSWindowDelegate {
    private let companion: Companion
    private var window: NSWindow?
    private var pairing: QRPairing?

    init(companion: Companion) { self.companion = companion }

    func show() {
        window?.close()
        let pairing = QRPairing { [weak self] new in
            try self?.companion.adopt(new)
            // This window, not one you may have opened since.
            let paired = self?.window
            Task {
                try? await Task.sleep(for: .seconds(2))
                paired?.close()
            }
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: PairingView(
            pairing: pairing,
            close: { [weak self] in self?.window?.close() },
            tryAgain: { [weak self] in self?.show() })))
        window.title = "Pair phone"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        self.pairing = pairing
        self.window = window
        pairing.start()
        window.center()
        // It would otherwise open behind other apps when it's started from the menu bar.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === window else { return }
        pairing?.stop()
        pairing = nil
        window = nil
    }
}

struct PairingView: View {
    let pairing: QRPairing
    var close: () -> Void = {}
    var tryAgain: () -> Void = {}

    var body: some View {
        VStack(spacing: 20) {
            switch pairing.state {
            case .starting:
                header("Pair your phone", "Getting a code…")
                ProgressView().frame(width: 224, height: 224)
            case .waiting(let code):
                header("Pair your phone", "On your phone, open Relay and tap **Scan the code**. If it was paired before, tap **Scan a new code** in its settings.")
                if let image = Self.image(for: code) {
                    Image(nsImage: image).interpolation(.none).resizable()
                        .frame(width: 224, height: 224)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.1)) }
                        .accessibilityLabel("Pairing code")
                }
                Text("Both need to be on the same Wi-Fi. Don't share this code.")
                    .font(.callout).foregroundStyle(.secondary)
            case .paired:
                result("checkmark.circle.fill", .green, "Paired", "Relay is connecting to your phone.")
            case .noNetwork:
                result("wifi.slash", .secondary, "This Mac isn't on a network",
                    "Connect it to the same Wi-Fi as your phone, then try again.")
            case .failed:
                result("exclamationmark.triangle.fill", .orange, "Pairing didn't work", "Try again with a new code.")
            }
            buttons
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 340)
    }

    private func header(_ title: String, _ explanation: LocalizedStringKey) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.title2.bold())
            Text(explanation)
        }
    }

    private func result(_ symbol: String, _ color: Color, _ title: String, _ explanation: LocalizedStringKey) -> some View {
        VStack(spacing: 16) {
            Image(systemName: symbol).font(.system(size: 52)).foregroundStyle(color).accessibilityHidden(true)
            header(title, explanation)
        }
        // About as tall as with the code, so the window doesn't jump.
        .frame(minHeight: 270)
    }

    private var buttons: some View {
        HStack {
            switch pairing.state {
            case .starting, .waiting:
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
            case .paired:
                Button("Done", action: close).keyboardShortcut(.defaultAction).tint(.brand)
            case .noNetwork, .failed:
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Try again", action: tryAgain).keyboardShortcut(.defaultAction).tint(.brand)
            }
        }
        .controlSize(.large)
    }

    static func image(for code: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(code.utf8)
        filter.correctionLevel = "M"
        // Scanners need the white border, which also keeps it readable in dark mode.
        guard let output = filter.outputImage else { return nil }
        let area = output.extent.insetBy(dx: -3, dy: -3)
        let framed = output.composited(over: CIImage(color: .white).cropped(to: area))
        guard let image = CIContext().createCGImage(framed, from: area) else { return nil }
        return NSImage(cgImage: image, size: area.size)
    }
}

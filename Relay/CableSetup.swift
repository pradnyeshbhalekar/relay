import Foundation
import IOKit

/// Does everything that needs a USB cable by itself as soon as the phone is plugged in, and asks for the cable
/// when something is missing, such as after the phone restarted.
@MainActor
final class CableSetup {
    enum Notice: Equatable { case plugIn, allowOnPhone, done(needsRestart: Bool), failed(RelayError) }

    /// What goes through adb, so that tests can do without a phone.
    @MainActor
    struct Steps {
        var isPluggedIn: () -> Bool = { USBPhone.isPluggedIn }
        var isPhone: (_ address: String) async throws -> Bool = { try await PhoneSetup.isOnCable(address: $0) }
        var allowCalls: () async throws -> Void = { try await PhoneSetup.allowCalls() }
        /// True if they weren't allowed yet.
        var allowHiddenCodes: () async throws -> Bool = { try await PhoneSetup.allowHiddenCodes() }
    }

    var onNotice: (Notice) -> Void = { _ in }
    /// Nothing is missing any more, so an earlier notice can go.
    var onReady: () -> Void = {}

    private let companion: Companion
    private let monitor: PhoneMonitor
    private let copies: PhoneCopies
    private let codes: LoginCodes
    private let defaults: UserDefaults
    private let steps: Steps
    private let pause: Duration
    private var usb: USBPhone?
    private var isChecking = false
    private var shouldCheckAgain = false

    private static let askedKey = "askedForCable"

    init(
        companion: Companion, monitor: PhoneMonitor, copies: PhoneCopies, codes: LoginCodes,
        defaults: UserDefaults = .standard, steps: Steps = Steps(), pause: Duration = .seconds(2)
    ) {
        self.companion = companion
        self.monitor = monitor
        self.copies = copies
        self.codes = codes
        self.defaults = defaults
        self.steps = steps
        self.pause = pause
    }

    func start() {
        let earlier = companion.onReady
        companion.onReady = { [weak self] in
            earlier()
            self?.check()
        }
        usb = USBPhone { [weak self] in self?.check() }
    }

    func check() {
        guard !isChecking else { return shouldCheckAgain = true }
        isChecking = true
        Task {
            repeat {
                shouldCheckAgain = false
                // The phone says what it allows right after connecting, and a cable takes a moment too.
                try? await Task.sleep(for: pause)
                await run()
            } while shouldCheckAgain
            isChecking = false
        }
    }

    private var canCheck: Bool { companion.info != nil && !companion.isAway && !monitor.hasCall }
    private var needsCopies: Bool { copies.isOn && copies.state == .off && copies.error != nil }

    private func run() async {
        guard canCheck else { return }
        let isPluggedIn = steps.isPluggedIn()
        if isPluggedIn {
            do { guard try await isPairedPhone() else { return } } catch {
                // Only worth a message if the cable was needed.
                if await isSomethingMissing() { onNotice(.failed(error as? RelayError ?? .commandFailed)) }
                return
            }
        }
        guard await isSomethingMissing() || isPluggedIn else { return ready() }
        guard isPluggedIn else { return await askForCable() }

        var didSomething = false, needsRestart = false
        do {
            if codes.isOn, try await steps.allowHiddenCodes() {
                codes.hiddenAllowed()
                didSomething = true
                needsRestart = true
            }
            if monitor.talksOnMac, await !monitor.sound.hasHelper() {
                try await monitor.sound.startHelperNow()
                didSomething = true
            }
            if needsCopies {
                copies.start()
                await copiesSettled()
                if let error = copies.error { throw error }
                didSomething = true
            }
            // Last, because the phone has to connect again after it.
            if companion.calls == nil {
                try await steps.allowCalls()
                companion.reconnect()
                didSomething = true
            }
        } catch {
            return onNotice(.failed(error as? RelayError ?? .commandFailed))
        }
        ready()
        if didSomething { onNotice(.done(needsRestart: needsRestart)) }
    }

    private func isSomethingMissing() async -> Bool {
        await copiesSettled()
        if companion.calls == nil || needsCopies { return true }
        return monitor.talksOnMac ? await !monitor.sound.hasHelper() : false
    }

    private func copiesSettled() async {
        for _ in 0..<60 where copies.state == .starting { try? await Task.sleep(for: .milliseconds(500)) }
    }

    /// Someone else's phone may be on the cable. Waits while the phone asks whether to trust this Mac.
    private func isPairedPhone() async throws -> Bool {
        var failures = 0, hasAsked = false
        for _ in 0..<60 {
            guard canCheck, steps.isPluggedIn(), let address = companion.phoneAddress else { return false }
            do { return try await steps.isPhone(address) } catch RelayError.cableNotAllowed {
                if !hasAsked { onNotice(.allowOnPhone) }
                hasAsked = true
            } catch {
                failures += 1
                if failures == 4 { throw error }
            }
            try? await Task.sleep(for: pause)
        }
        return false
    }

    private func askForCable() async {
        // Once, and again the next day if it's still missing.
        if let asked = defaults.object(forKey: Self.askedKey) as? Date, asked > .now - 12 * 3600 { return }
        // Wireless debugging may be on, and then there's no need for a cable.
        if companion.calls != nil, !needsCopies, (try? await monitor.sound.startHelperNow()) != nil { return ready() }
        guard canCheck, !steps.isPluggedIn() else { return }
        defaults.set(Date.now, forKey: Self.askedKey)
        onNotice(.plugIn)
    }

    private func ready() {
        defaults.removeObject(forKey: Self.askedKey)
        onReady()
    }
}

/// Notices a phone with USB debugging on. macOS says when one is plugged in, so nothing has to keep looking.
@MainActor
final class USBPhone {
    private let onPluggedIn: () -> Void
    private var port: IONotificationPortRef?
    private var found: io_iterator_t = 0

    /// The part of a USB connection that adb uses, on any Android phone.
    private static var matching: CFDictionary {
        let adb = ["bInterfaceClass": 255, "bInterfaceSubClass": 66, "bInterfaceProtocol": 1]
        return ["IOProviderClass": "IOUSBHostInterface", "IOPropertyMatch": adb] as [String: Any] as CFDictionary
    }

    static var isPluggedIn: Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return false }
        IOObjectRelease(service)
        return true
    }

    /// Lasts as long as Relay runs.
    init(onPluggedIn: @escaping () -> Void) {
        self.onPluggedIn = onPluggedIn
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        IONotificationPortSetDispatchQueue(port, .main)
        IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, Self.matching, { context, _ in
            guard let context else { return }
            let phone = Unmanaged<USBPhone>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { if phone.takeAll() { phone.onPluggedIn() } }
        }, Unmanaged.passRetained(self).toOpaque(), &found)
        // macOS only tells about new ones after these are taken. One that's already there is checked on connecting.
        _ = takeAll()
    }

    private func takeAll() -> Bool {
        var hasAny = false
        while case let service = IOIteratorNext(found), service != 0 {
            IOObjectRelease(service)
            hasAny = true
        }
        return hasAny
    }
}

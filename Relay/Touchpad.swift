import AppKit
import ApplicationServices
import Observation

/// Lets the phone move this Mac's pointer and type. Off until you turn it on, because it can then do anything you can.
@MainActor @Observable
final class Touchpad {
    enum Status: String { case on, off, notAllowed }
    enum Input: Equatable {
        enum Key: String { case `return`, delete, escape, tab, left, right, up, down, space }
        case move(Double, Double), scroll(Double, Double)
        case click, rightClick, down, up, end
        case type(String), key(Key)
    }

    var isOn: Bool {
        didSet {
            guard isOn != oldValue else { return }
            defaults.set(isOn, forKey: Self.savedKey)
            if !isOn { letGo() }
            check(asks: isOn)
        }
    }
    private(set) var isAllowed = false
    var status: Status { !isOn ? .off : isAllowed ? .on : .notAllowed }

    @ObservationIgnored private let companion: Companion
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let allowed: (_ asks: Bool) -> Bool
    @ObservationIgnored private let isLocked: () -> Bool
    @ObservationIgnored private let post: (CGEvent) -> Void
    @ObservationIgnored private var waiting: Task<Void, Never>?

    @ObservationIgnored private var isHolding = false
    @ObservationIgnored private var place = CGPoint.zero
    @ObservationIgnored private var moved = Date.distantPast
    @ObservationIgnored private var clicked = Date.distantPast
    @ObservationIgnored private var clickPlace = CGPoint.zero
    @ObservationIgnored private var clicks = 0
    /// What's left of a scroll after whole pixels.
    @ObservationIgnored private var rest = CGPoint.zero

    private static let savedKey = "usesTouchpad"

    init(
        companion: Companion, defaults: UserDefaults = .standard,
        allowed: @escaping (_ asks: Bool) -> Bool = {
            // The constant for this isn't safe to use from Swift 6.
            AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": $0] as CFDictionary)
        },
        isLocked: @escaping () -> Bool = {
            (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
        },
        post: @escaping (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }
    ) {
        self.companion = companion
        self.defaults = defaults
        self.allowed = allowed
        self.isLocked = isLocked
        self.post = post
        isOn = defaults.bool(forKey: Self.savedKey)
        companion.onTouch = { [weak self] in self?.take($0) }
        companion.onTouchEnded = { [weak self] in self?.letGo() }
        check(asks: false)
    }

    /// macOS doesn't tell when you allow it, so this looks until you have.
    private func check(asks: Bool) {
        waiting?.cancel()
        waiting = nil
        isAllowed = isOn && allowed(asks)
        companion.touchpad = status
        guard isOn, !isAllowed else { return }
        waiting = Task {
            while !Task.isCancelled, !allowed(false) { try? await Task.sleep(for: .seconds(2)) }
            guard !Task.isCancelled else { return }
            isAllowed = true
            companion.touchpad = status
        }
    }

    private func take(_ input: Input) {
        guard status == .on else { return }
        // The phone must never be able to type at the lock screen. Letting go is always fine.
        if input != .up, input != .end, isLocked() { return letGo() }
        switch input {
        case .move(let x, let y): move(x, y)
        case .scroll(let x, let y): scroll(x, y)
        case .click:
            press()
            letGo()
        case .down: press()
        case .up, .end: letGo()
        case .rightClick:
            letGo()
            mouse(.rightMouseDown, .right, at: pointer)
            mouse(.rightMouseUp, .right, at: pointer)
        case .type(let text): type(text)
        case .key(let key): tap(key)
        }
        // You may have turned it off in System Settings since. Clicks are rare enough to check.
        switch input {
        case .click, .down, .rightClick: if !allowed(false) { check(asks: false) }
        default: break
        }
    }

    // MARK: The pointer

    private var pointer: CGPoint {
        // macOS can be a moment behind while it's moving.
        Date.now.timeIntervalSince(moved) < 0.2 ? place : CGEvent(source: nil)?.location ?? place
    }

    private func move(_ x: Double, _ y: Double) {
        // Slow movement is precise, and fast movement crosses the screen.
        let speed = min(1.3 + hypot(x, y) * 0.12, 5)
        let from = pointer
        place = Self.keepOnScreen(CGPoint(x: from.x + x * speed, y: from.y + y * speed), from: from)
        moved = .now
        mouse(isHolding ? .leftMouseDragged : .mouseMoved, .left, at: place)
    }

    static func keepOnScreen(_ point: CGPoint, from: CGPoint) -> CGPoint {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &count)
        let screens = ids.prefix(Int(count)).map(CGDisplayBounds)
        if screens.contains(where: { $0.contains(point) }) { return point }
        guard let screen = screens.first(where: { $0.contains(from) }) ?? screens.first else { return point }
        return CGPoint(x: min(max(point.x, screen.minX), screen.maxX - 1), y: min(max(point.y, screen.minY), screen.maxY - 1))
    }

    private func press() {
        guard !isHolding else { return }
        let place = pointer
        let isAgain = Date.now.timeIntervalSince(clicked) < NSEvent.doubleClickInterval
            && hypot(place.x - clickPlace.x, place.y - clickPlace.y) < 5
        clicks = isAgain ? clicks + 1 : 1
        clicked = .now
        clickPlace = place
        isHolding = true
        mouse(.leftMouseDown, .left, at: place)
    }

    /// Also when the phone goes away in the middle of a drag.
    private func letGo() {
        guard isHolding else { return }
        isHolding = false
        mouse(.leftMouseUp, .left, at: pointer)
    }

    private func mouse(_ type: CGEventType, _ button: CGMouseButton, at place: CGPoint) {
        guard let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: place, mouseButton: button) else { return }
        // Otherwise a key held on the Mac's keyboard would count.
        event.flags = []
        switch type {
        case .leftMouseDown, .leftMouseUp: event.setIntegerValueField(.mouseEventClickState, value: Int64(clicks))
        case .rightMouseDown, .rightMouseUp: event.setIntegerValueField(.mouseEventClickState, value: 1)
        default: break
        }
        post(event)
    }

    private func scroll(_ x: Double, _ y: Double) {
        rest.x += x * 2
        rest.y += y * 2
        let whole = CGPoint(x: rest.x.rounded(.towardZero), y: rest.y.rounded(.towardZero))
        guard whole != .zero else { return }
        rest.x -= whole.x
        rest.y -= whole.y
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
            wheel1: Int32(whole.y), wheel2: Int32(whole.x), wheel3: 0) else { return }
        event.flags = []
        post(event)
    }

    // MARK: The keyboard

    private func type(_ text: String) {
        for character in text {
            switch character {
            case "\n", "\r", "\r\n": tap(.return)
            case "\t": tap(.tab)
            default:
                // As text rather than keys, so that it's the same with any keyboard layout.
                let units = Array(String(character).utf16)
                press(0) { $0.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units) }
            }
        }
    }

    private func tap(_ key: Input.Key) {
        let code: CGKeyCode = switch key {
        case .return: 36
        case .tab: 48
        case .space: 49
        case .delete: 51
        case .escape: 53
        case .left: 123
        case .right: 124
        case .down: 125
        case .up: 126
        }
        press(code) { _ in }
    }

    private func press(_ code: CGKeyCode, _ change: (CGEvent) -> Void) {
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown) else { return }
            event.flags = []
            change(event)
            post(event)
        }
    }
}

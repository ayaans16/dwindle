import AppKit
import ApplicationServices

/// Marks key events Dwindle posts itself, so the tap lets them through.
private let repostMarker: Int64 = 0x434C_4950  // "CLIP"

@MainActor
protocol PasteGuardDelegate: AnyObject {
    /// Called on the main thread from inside the event tap for every Cmd+V.
    /// Return true to hold (swallow) the keystroke. Must return quickly: macOS
    /// disables a tap whose callback is slow.
    func pasteGuardShouldHold(_ keyDown: CGEvent) -> Bool
}

/// An active event tap on Cmd+V (PRD F5). Holding a keystroke needs an active
/// tap, which needs the Accessibility permission. Only key-down events are
/// examined, and only to tell whether they are Cmd+V; nothing is recorded.
@MainActor
final class PasteGuard {
    weak var delegate: PasteGuardDelegate?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { tap != nil }

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Adds Dwindle to the Accessibility list and shows the system prompt.
    /// Only called after the user turns the paste guard on.
    static func requestTrust() {
        // The value of kAXTrustedCheckOptionPrompt, which Swift 6 won't read
        // from a global var.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        if let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        {
            NSWorkspace.shared.open(url)
        }
    }

    /// Returns false if macOS refused the tap (no Accessibility permission).
    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: mask, callback: pasteGuardTapCallback,
                userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        tap = nil
        source = nil
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .keyDown:
            guard Self.isPaste(event),
                event.getIntegerValueField(.eventSourceUserData) != repostMarker
            else { return false }
            return delegate?.pasteGuardShouldHold(event) ?? false
        default:
            return false
        }
    }

    /// Cmd+V, with or without Shift or Option ("paste and match style").
    /// Compares the typed character, not the physical key, so other keyboard
    /// layouts work.
    static func isPaste(_ event: CGEvent) -> Bool {
        let flags = event.flags
        guard flags.contains(.maskCommand), !flags.contains(.maskControl) else { return false }
        guard let characters = NSEvent(cgEvent: event)?.charactersIgnoringModifiers else {
            return false
        }
        return characters.lowercased() == "v"
    }

    /// Sends a held Cmd+V again, marked so the tap lets it through.
    static func repost(_ keyDown: CGEvent) {
        guard let down = keyDown.copy(), let up = keyDown.copy() else { return }
        up.type = .keyUp
        for event in [down, up] {
            event.setIntegerValueField(.eventSourceUserData, value: repostMarker)
            event.post(tap: .cghidEventTap)
        }
    }
}

/// The C callback. The tap's run loop source is on the main run loop, so this
/// always runs on the main thread.
private func pasteGuardTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let pasteGuard = Unmanaged<PasteGuard>.fromOpaque(userInfo).takeUnretainedValue()
    // The event never leaves this synchronous call on the main thread.
    nonisolated(unsafe) let event = event
    let hold = MainActor.assumeIsolated { pasteGuard.handle(type: type, event: event) }
    return hold ? nil : Unmanaged.passUnretained(event)
}

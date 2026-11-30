import AppKit
import Carbon
import IOKit.hidsystem
import SwiftUI

struct KeyboardPracticeArea: NSViewRepresentable {
    let onInput: (KeyboardPracticeResponder.Input) -> Void

    func makeNSView(context: Context) -> KeyboardPracticeResponder {
        let view = KeyboardPracticeResponder(frame: .zero)
        view.title = "Click to focus keyboard practice"
        view.bezelStyle = .rounded
        view.onInput = onInput
        return view
    }

    func updateNSView(_ view: KeyboardPracticeResponder, context: Context) {
        view.onInput = onInput
    }
}

final class KeyboardPracticeResponder: NSButton {
    enum Input {
        case down(UInt16, repeating: Bool)
        case up(UInt16)
        case reset
    }

    var onInput: (Input) -> Void = { _ in }
    var isProtected: () -> Bool = { IsSecureEventInputEnabled() }
    var isAppActive: () -> Bool = { NSApp.isActive }
    private var armed = false

    override var acceptsFirstResponder: Bool { armed }

    override func becomeFirstResponder() -> Bool {
        armed && super.becomeFirstResponder()
    }

    override func mouseDown(with event: NSEvent) {
        guard let window, window.isKeyWindow, isAppActive() else { return }
        armed = true
        if window.makeFirstResponder(self), window.firstResponder === self {
            title = "Keyboard practice focused"
        } else {
            stopPractice()
        }
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        stopPractice()
        return true
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        let center = NotificationCenter.default
        let windowNotifications = [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification]
        if let window {
            for name in windowNotifications {
                center.removeObserver(self, name: name, object: window)
            }
            center.removeObserver(self, name: NSApplication.didResignActiveNotification, object: NSApp)
            if window !== newWindow { stopPractice() }
        }
        guard let newWindow else { return }
        for name in windowNotifications {
            center.addObserver(self, selector: #selector(stopPractice), name: name, object: newWindow)
        }
        center.addObserver(self, selector: #selector(stopPractice),
                           name: NSApplication.didResignActiveNotification, object: NSApp)
    }

    @objc private func stopPractice() {
        armed = false
        title = "Click to focus keyboard practice"
        onInput(.reset)
    }

    private func canPractice() -> Bool {
        guard armed, window?.firstResponder === self, window?.isKeyWindow == true, isAppActive() else {
            if armed { stopPractice() }
            return false
        }
        guard !isProtected() else {
            onInput(.reset)
            return false
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        // Leave key equivalents and keyboard navigation to AppKit.
        guard canPractice(), event.modifierFlags.intersection([.command, .control]).isEmpty,
              event.keyCode != 0x30 else {
            nextResponder?.keyDown(with: event)
            return
        }
        onInput(.down(event.keyCode, repeating: event.isARepeat))
    }

    override func keyUp(with event: NSEvent) {
        if canPractice() { onInput(.up(event.keyCode)) }
        nextResponder?.keyUp(with: event)
    }

    override func flagsChanged(with event: NSEvent) {
        if canPractice() {
            let code = event.keyCode
            let mask: Int32
            // The device-side bits distinguish releasing one modifier while its partner is held.
            switch code {
            case 0x36: mask = NX_DEVICERCMDKEYMASK
            case 0x37: mask = NX_DEVICELCMDKEYMASK
            case 0x38: mask = NX_DEVICELSHIFTKEYMASK
            case 0x39: mask = NX_ALPHASHIFTMASK
            case 0x3A: mask = NX_DEVICELALTKEYMASK
            case 0x3B: mask = NX_DEVICELCTLKEYMASK
            case 0x3C: mask = NX_DEVICERSHIFTKEYMASK
            case 0x3D: mask = NX_DEVICERALTKEYMASK
            case 0x3E: mask = NX_DEVICERCTLKEYMASK
            default: mask = 0
            }
            if mask != 0 {
                onInput(event.modifierFlags.rawValue & UInt(mask) != 0
                        ? .down(code, repeating: false) : .up(code))
            }
        }
        nextResponder?.flagsChanged(with: event)
    }
}

import AppKit

@main
@MainActor
struct KeyboardPracticeSmoke {
    // Exercise AppKit's responder chain without stealing desktop activation.
    private final class TestWindow: NSWindow {
        override var isKeyWindow: Bool { true }
    }

    static func main() {
        let app = NSApplication.shared
        let window = TestWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 120),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let area = KeyboardPracticeResponder(frame: NSRect(x: 0, y: 0, width: 260, height: 32))
        window.contentView?.addSubview(area)
        var model = ReactiveKeyboard()
        var protected = false
        area.isProtected = { protected }
        area.isAppActive = { true }
        area.onInput = { input in
            switch input {
            case let .down(code, repeating): model.press(code, repeating: repeating)
            case let .up(code): model.release(code)
            case .reset: model.reset()
            }
        }
        func key(_ type: NSEvent.EventType, _ code: UInt16,
                 _ flags: NSEvent.ModifierFlags = [], repeat repeating: Bool = false) {
            let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags,
                                         timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                         characters: "", charactersIgnoringModifiers: "",
                                         isARepeat: repeating, keyCode: code)!
            window.sendEvent(event)
        }
        func click() {
            let event = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 10, y: 10),
                                           modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            area.mouseDown(with: event)
        }

        window.makeFirstResponder(area)
        require(model.pressed.isEmpty && window.firstResponder !== area, "No practice focus before click")
        click()
        require(window.firstResponder === area, "Click gives practice area first responder")
        key(.keyDown, 0x00)
        key(.keyDown, 0x7B)
        key(.keyDown, 0x00, repeat: true)
        require(model.pressed == [0x00, 0x7B], "Simultaneous focused keys survive repeat")
        key(.keyUp, 0x00)
        require(model.pressed == [0x7B], "Release clears only the released key")
        key(.flagsChanged, 0x38, [.shift, .init(rawValue: 0x02)])
        key(.flagsChanged, 0x3C, [.shift, .init(rawValue: 0x06)])
        key(.flagsChanged, 0x38, [.shift, .init(rawValue: 0x04)])
        require(model.pressed == [0x7B, 0x3C], "Releasing left Shift leaves right Shift held")
        key(.keyDown, 0x00, .command)
        require(!model.pressed.contains(0x00), "Command shortcut is not practiced")
        protected = true
        key(.keyDown, 0x00)
        require(model.pressed.isEmpty, "Secure input clears highlights without practicing the key")
        protected = false
        key(.keyDown, 0x00, repeat: true)
        require(model.pressed.isEmpty, "Repeat after reset does not relatch")
        key(.keyDown, 0x00)
        require(model.pressed == [0x00], "Practice resumes after protection clears")
        require(window.makeFirstResponder(nil) && model.pressed.isEmpty, "Responder loss resets")
        click()
        key(.keyDown, 0x00)
        require(model.pressed == [0x00], "Key is held before app loss")
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: app)
        require(model.pressed.isEmpty, "App loss notification resets")
        key(.keyDown, 0x00)
        require(model.pressed.isEmpty, "App loss requires a fresh click")
        click()
        key(.keyDown, 0x00)
        require(model.pressed == [0x00], "Key is held before window loss")
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        require(model.pressed.isEmpty, "Window loss notification resets")
        click()
        key(.keyDown, 0x00)
        require(model.pressed == [0x00], "Key is held before close")
        window.isReleasedWhenClosed = false
        window.close()
        require(model.pressed.isEmpty, "Closing the window resets")
        print("PASS: focused keyboard practice responder")
    }

    private static func require(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else { fputs("FAIL: \(message)\n", stderr); exit(EXIT_FAILURE) }
    }
}

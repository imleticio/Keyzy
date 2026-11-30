import Carbon
import CoreGraphics
import IOKit.hidsystem

// No text, CGEvent, or application identity crosses into the feedback layer.
enum PhysicalKeyInput: Equatable {
    case down(UInt16, repeating: Bool)
    case up(UInt16)
    case reset
}

@MainActor
final class GlobalKeyboardInput {
    enum State: Equatable {
        case off, unavailable, suspended, permissionRequired, tapUnavailable, listening
    }

    private let unlocked: () -> Bool?
    private let secure: () -> Bool
    private let permitted: () -> Bool
    private let requestPermission: () -> Void
    private let attach: (@escaping (CGEventType, CGEvent) -> CGEvent) -> Bool
    private let detach: () -> Void
    private let output: (PhysicalKeyInput) -> Void
    private var pending: [PhysicalKeyInput] = []
    private var interruption: State?
    private var flushScheduled = false
    private(set) var state: State = .off {
        didSet { if oldValue != state { onStateChange(state) } }
    }
    var onStateChange: (State) -> Void = { _ in }

    init(unlocked: @escaping () -> Bool?, secure: @escaping () -> Bool,
         permitted: @escaping () -> Bool, requestPermission: @escaping () -> Void,
         attach: @escaping (@escaping (CGEventType, CGEvent) -> CGEvent) -> Bool,
         detach: @escaping () -> Void, output: @escaping (PhysicalKeyInput) -> Void) {
        self.unlocked = unlocked
        self.secure = secure
        self.permitted = permitted
        self.requestPermission = requestPermission
        self.attach = attach
        self.detach = detach
        self.output = output
    }

    static func system(output: @escaping (PhysicalKeyInput) -> Void) -> GlobalKeyboardInput {
        let tap = PassiveKeyboardTap()
        return GlobalKeyboardInput(
            unlocked: {
                let session = CGSessionCopyCurrentDictionary() as? [String: Any]
                return unlockedState(from: session)
            }, secure: IsSecureEventInputEnabled,
            permitted: CGPreflightListenEventAccess,
            requestPermission: { _ = CGRequestListenEventAccess() },
            attach: tap.start, detach: tap.stop, output: output)
    }

    // Fail closed if the session dictionary is unavailable, off-console, not logged in,
    // or carries a malformed lock flag. macOS omits CGSSessionScreenIsLocked while unlocked
    // and sets it to true while locked; lock/sleep/session notices also suspend capture.
    static func unlockedState(from session: [String: Any]?) -> Bool? {
        guard let session else { return nil }
        guard let onConsole = booleanValue(session[kCGSessionOnConsoleKey]),
              let loginDone = booleanValue(session[kCGSessionLoginDoneKey])
        else { return nil }
        guard onConsole, loginDone else { return false }
        if let rawLock = session["CGSSessionScreenIsLocked"] {
            guard let isLocked = booleanValue(rawLock) else { return nil }
            return !isLocked
        }
        return true
    }

    private static func booleanValue(_ raw: Any?) -> Bool? {
        guard let number = raw as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID()
        else { return nil }
        return number.boolValue
    }

    func enable() {
        guard state != .listening else { return }
        if let block = blockedState() {
            state = block
            if block == .permissionRequired { requestPermission() }
            return
        }
        state = attach { [weak self] type, event in self?.receive(type, event) ?? event }
            ? .listening : .tapUnavailable
    }

    func disable() { stop(as: .off) }
    func suspend() { if state == .listening { stop(as: .suspended) } }

    private func blockedState() -> State? {
        guard let unlocked = unlocked() else { return .unavailable }
        guard unlocked, !secure() else { return .suspended }
        return permitted() ? nil : .permissionRequired
    }

    private func stop(as next: State) {
        let wasListening = state == .listening
        pending.removeAll()
        interruption = nil
        if wasListening { detach() }
        state = next
        if wasListening { output(.reset) }
    }

    func receive(_ type: CGEventType, _ event: CGEvent) -> CGEvent {
        guard state == .listening, interruption == nil else { return event }
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            interrupt(as: .suspended)
        case .keyDown, .keyUp, .flagsChanged:
            if let block = blockedState() {
                interrupt(as: block)
            } else if pending.count == 32 {
                interrupt(as: .suspended)
            } else if let input = Self.decode(type, event) {
                pending.append(input)
                scheduleFlush()
            }
        default: break
        }
        return event
    }

    private func interrupt(as next: State) {
        pending.removeAll()
        interruption = next
        scheduleFlush()
    }

    private func scheduleFlush() {
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.flushScheduled = false
            self?.flush()
        }
    }

    func flush() {
        guard state == .listening else { return }
        if let block = interruption ?? blockedState() { stop(as: block); return }
        let batch = pending
        pending.removeAll()
        for input in batch {
            guard state == .listening else { break }
            if let block = interruption ?? blockedState() { stop(as: block); break }
            output(input)
        }
    }

    private static func decode(_ type: CGEventType, _ event: CGEvent) -> PhysicalKeyInput? {
        guard let code = UInt16(exactly: event.getIntegerValueField(.keyboardEventKeycode)) else { return nil }
        switch type {
        case .keyDown: return .down(code, repeating: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        case .keyUp: return .up(code)
        case .flagsChanged:
            let mask: Int32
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
            default: return nil
            }
            return event.flags.rawValue & UInt64(mask) != 0 ? .down(code, repeating: false) : .up(code)
        default: return nil
        }
    }
}

@MainActor
private final class PassiveKeyboardTap {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var receive: ((CGEventType, CGEvent) -> CGEvent)?

    func start(_ receive: @escaping (CGEventType, CGEvent) -> CGEvent) -> Bool {
        let mask = [CGEventType.keyDown, .keyUp, .flagsChanged].reduce(CGEventMask(0)) {
            $0 | (1 << $1.rawValue)
        }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: { _, type, event, context in
                if let context {
                    // This tap's source is installed only on the main run loop.
                    MainActor.assumeIsolated {
                        let tap = Unmanaged<PassiveKeyboardTap>.fromOpaque(context).takeUnretainedValue()
                        _ = tap.receive?(type, event)
                    }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            CFMachPortInvalidate(port)
            return false
        }
        self.receive = receive
        self.port = port
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        guard CGEvent.tapIsEnabled(tap: port) else { stop(); return false }
        return true
    }

    func stop() {
        if let port { CFMachPortInvalidate(port) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        source = nil
        port = nil
        receive = nil
    }
}

import CoreGraphics

@main
@MainActor
struct GlobalKeyboardInputSmoke {
    static func main() {
        var unlocked: Bool? = nil
        var secure = false
        var permission = false
        var requests = 0
        var starts = 0
        var stops = 0
        var attaches = true
        var output: [PhysicalKeyInput] = []
        let input = GlobalKeyboardInput(
            unlocked: { unlocked }, secure: { secure }, permitted: { permission },
            requestPermission: { requests += 1 },
            attach: { _ in starts += 1; return attaches }, detach: { stops += 1 },
            output: { output.append($0) })
        let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true)!
        let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false)!
        let shift = CGEvent(keyboardEventSource: nil, virtualKey: 0x38, keyDown: true)!
        shift.flags = CGEventFlags(rawValue: 0x00000002)
        let shiftUp = CGEvent(keyboardEventSource: nil, virtualKey: 0x38, keyDown: false)!

        input.enable()
        precondition(input.state == .unavailable && starts == 0 && requests == 0 && output.isEmpty)
        unlocked = false
        input.enable()
        precondition(input.state == .suspended && starts == 0 && requests == 0 && output.isEmpty)
        unlocked = true
        secure = true
        input.enable()
        precondition(input.state == .suspended && starts == 0 && requests == 0 && output.isEmpty)
        secure = false
        input.enable()
        precondition(input.state == .permissionRequired && starts == 0 && requests == 1 && output.isEmpty)
        permission = true
        attaches = false
        input.enable()
        precondition(input.state == .tapUnavailable && starts == 1 && output.isEmpty)
        attaches = true
        input.enable()
        precondition(input.state == .listening && starts == 2)
        precondition(input.receive(.keyDown, down) === down)
        precondition(input.receive(.keyUp, up) === up)
        precondition(input.receive(.flagsChanged, shift) === shift)
        precondition(input.receive(.flagsChanged, shiftUp) === shiftUp)
        precondition(output.isEmpty)
        input.flush()
        precondition(output == [.down(0, repeating: false), .up(0), .down(0x38, repeating: false), .up(0x38)])
        output.removeAll()
        down.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        _ = input.receive(.keyDown, down)
        input.flush()
        precondition(output == [.down(0, repeating: true)])
        output.removeAll()

        _ = input.receive(.keyDown, down)
        secure = true
        input.flush()
        precondition(input.state == .suspended && stops == 1 && output == [.reset])
        secure = false
        input.enable()
        input.suspend()
        precondition(input.state == .suspended && stops == 2 && output == [.reset, .reset])
        precondition(input.receive(.keyDown, down) === down)
        input.flush()
        precondition(output == [.reset, .reset])
        input.enable()
        permission = false
        precondition(input.receive(.keyDown, down) === down)
        input.flush()
        precondition(input.state == .permissionRequired && stops == 3 && requests == 1 && output.last == .reset)
        permission = true
        input.enable()
        _ = input.receive(.keyDown, down)
        unlocked = false
        precondition(input.receive(.keyDown, down) === down)
        input.flush()
        precondition(input.state == .suspended && stops == 4 && output.last == .reset)
        unlocked = true
        input.enable()
        for _ in 0..<33 { _ = input.receive(.keyDown, down) }
        input.flush()
        precondition(input.state == .suspended && stops == 5 && output == Array(repeating: .reset, count: 5))
        input.enable()
        precondition(input.receive(.tapDisabledByTimeout, down) === down)
        input.flush()
        precondition(input.state == .suspended && stops == 6 && output.last == .reset)
        input.enable()
        _ = input.receive(.keyDown, down)
        input.disable()
        input.flush()
        precondition(input.state == .off && stops == 7 && output == Array(repeating: .reset, count: 7))
        print("Global keyboard input smoke passed (synthetic events only)")
    }
}

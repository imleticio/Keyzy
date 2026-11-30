import Darwin

@main
struct ReactiveKeyboardSmoke {
    static func main() {
        let ansi = KeyboardLayout.ansi.rows
        let iso = KeyboardLayout.iso.rows
        require(ansi[1].first?.code == 0x32 && ansi[2].last?.code == 0x2A, "ANSI top-left and backslash positions")
        require(iso[1].first?.code == 0x0A && iso[4].dropFirst().first?.code == 0x32, "ISO top-left and extra lower-left positions")
        require(iso[2].last?.code == 0x1E && iso[3].suffix(2).map(\.code) == [0x2A, 0x24], "ISO key beside Return")
        for rows in [ansi, iso] {
            let codes = rows.flatMap { $0.map(\.code) }
            require(Set(codes).count == codes.count, "Unique physical keycodes")
            require(Set([0x00, 0x24, 0x30, 0x31, 0x33, 0x35, 0x7B, 0x7C, 0x7D, 0x7E]).isSubset(of: Set(codes)), "Representative ordinary and special keys")
            require(Set([0x36, 0x37, 0x38, 0x3A, 0x3B, 0x3C, 0x3D, 0x3E]).isSubset(of: Set(codes)), "Distinct left and right modifiers")
        }
        var keyboard = ReactiveKeyboard()
        keyboard.press(0x00, repeating: true)
        require(keyboard.pressed.isEmpty, "Orphan repeat must not relatch a key")
        keyboard.press(0x00)
        require(keyboard.pressed == [0x00], "Single press highlights A")
        keyboard.press(0x38)
        keyboard.press(0x3C)
        keyboard.press(0x00, repeating: true)
        keyboard.press(0x00)
        keyboard.press(0x0A)
        keyboard.press(0xFFFF)
        require(keyboard.pressed == [0x00, 0x38, 0x3C], "Simultaneous keys survive repeat, duplicate down and unknown keys")
        keyboard.release(0x00)
        keyboard.press(0x00, repeating: true)
        keyboard.release(0x38)
        keyboard.release(0xFFFF)
        require(keyboard.pressed == [0x3C], "One release clears repeated A; left release leaves right Shift")
        keyboard.reset()
        require(keyboard.pressed.isEmpty, "Capture loss or close clears all highlights")
        keyboard.press(0x00)
        keyboard.select(.iso)
        require(keyboard.pressed.isEmpty && keyboard.layout == .iso, "Changing layout clears highlights")
        keyboard.press(0x0A)
        keyboard.press(0x32)
        require(keyboard.pressed == [0x0A, 0x32], "Both ISO positions can be held together after reset")
        print("PASS: reactive keyboard mapping and synthetic state")
    }

    private static func require(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else { fputs("FAIL: \(message)\n", stderr); exit(EXIT_FAILURE) }
    }
}

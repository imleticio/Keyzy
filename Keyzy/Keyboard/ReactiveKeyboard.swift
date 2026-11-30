struct PreviewKey: Identifiable {
    let code: UInt16
    let legend: String
    var id: UInt16 { code }
}

enum KeyboardLayout: String, CaseIterable {
    case ansi = "ANSI", iso = "ISO"

    var rows: [[PreviewKey]] { self == .ansi ? Self.ansiRows : Self.isoRows }

    private static let ansiRows = makeRows(iso: false)
    private static let isoRows = makeRows(iso: true)

    // macOS virtual keycodes (HIToolbox/Events.h), not USB HID usages.
    private static func makeRows(iso: Bool) -> [[PreviewKey]] {
        let backslash: (UInt16, String) = (0x2A, "\\")
        let rows: [[(UInt16, String)]] = [
            [(0x35, "Esc"), (0x7A, "F1"), (0x78, "F2"), (0x63, "F3")],
            [iso ? (0x0A, "§") : (0x32, "`"), (0x12, "1"), (0x13, "2"), (0x14, "3"),
             (0x15, "4"), (0x17, "5"), (0x16, "6"), (0x1A, "7"), (0x1C, "8"),
             (0x19, "9"), (0x1D, "0"), (0x1B, "-"), (0x18, "="), (0x33, "Delete")],
            [(0x30, "Tab"), (0x0C, "Q"), (0x0D, "W"), (0x0E, "E"), (0x0F, "R"),
             (0x11, "T"), (0x10, "Y"), (0x20, "U"), (0x22, "I"), (0x1F, "O"),
             (0x23, "P"), (0x21, "["), (0x1E, "]")] + (iso ? [] : [backslash]),
            [(0x39, "Caps"), (0x00, "A"), (0x01, "S"), (0x02, "D"), (0x03, "F"),
             (0x05, "G"), (0x04, "H"), (0x26, "J"), (0x28, "K"), (0x25, "L"),
             (0x29, ";"), (0x27, "'")] + (iso ? [backslash] : []) + [(0x24, "Return")],
            [(0x38, "L ⇧")] + (iso ? [(0x32, "`")] : []) +
            [(0x06, "Z"), (0x07, "X"), (0x08, "C"), (0x09, "V"), (0x0B, "B"),
             (0x2D, "N"), (0x2E, "M"), (0x2B, ","), (0x2F, "."), (0x2C, "/"), (0x3C, "R ⇧")],
            [(0x3B, "L ⌃"), (0x3A, "L ⌥"), (0x37, "L ⌘"), (0x31, "Space"),
             (0x36, "R ⌘"), (0x3D, "R ⌥"), (0x3E, "R ⌃"),
             (0x7B, "←"), (0x7D, "↓"), (0x7E, "↑"), (0x7C, "→")]
        ]
        return rows.map { $0.map { PreviewKey(code: $0.0, legend: $0.1) } }
    }
}

struct ReactiveKeyboard {
    private(set) var layout = KeyboardLayout.ansi
    private(set) var pressed: Set<UInt16> = []

    mutating func select(_ layout: KeyboardLayout) {
        guard layout != self.layout else { return }
        reset()
        self.layout = layout
    }

    mutating func press(_ code: UInt16, repeating: Bool = false) {
        // Repeats never change held state, including after reset or release.
        guard !repeating, layout.rows.contains(where: { $0.contains(where: { $0.code == code }) }) else { return }
        pressed.insert(code)
    }

    mutating func release(_ code: UInt16) { pressed.remove(code) }
    mutating func reset() { pressed.removeAll() }
}

import AppKit
import SwiftUI

struct KeyboardPreview: View {
    @State private var keyboard = ReactiveKeyboard()
    private let sample: UInt16 = 0x00
    private let modifier: UInt16 = 0x38

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Physical layout", selection: Binding(
                get: { keyboard.layout }, set: { keyboard.select($0) }
            )) {
                ForEach(KeyboardLayout.allCases, id: \.self) { layout in
                    Text(layout.rawValue).tag(layout)
                }
            }
            .pickerStyle(.segmented)

            Text("Sample legends. Use the buttons below to simulate input.")
                .foregroundStyle(.secondary)

            Grid(alignment: .leading, verticalSpacing: 4) {
                ForEach(Array(keyboard.layout.rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 4) {
                        ForEach(row) { key in
                            let held = keyboard.pressed.contains(key.code)
                            Text(key.legend)
                                .font(.caption)
                                .frame(minWidth: key.code == 0x31 ? 65 : 24, minHeight: 24)
                                .padding(.horizontal, 3)
                                .background(held ? Color.accentColor : Color.secondary.opacity(0.12),
                                            in: RoundedRectangle(cornerRadius: 4))
                                .foregroundStyle(held ? Color.white : Color.primary)
                                .accessibilityValue(held ? "Pressed" : "Released")
                        }
                    }
                }
            }

            HStack {
                Button("Press A") { keyboard.press(sample) }
                Button("Press Shift") { keyboard.press(modifier) }
                Button("Repeat A") { keyboard.press(sample, repeating: true) }
                    .disabled(!keyboard.pressed.contains(sample))
                Button("Release A") { keyboard.release(sample) }
                Button("Release Shift") { keyboard.release(modifier) }
            }
            Button("Simulate Capture Loss") { keyboard.reset() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            // Settings retains its window on close, so do not rely on view disappearance.
            guard let window = note.object as? NSWindow,
                  window.contentViewController is NSHostingController<SettingsView> else { return }
            keyboard.reset()
        }
    }
}

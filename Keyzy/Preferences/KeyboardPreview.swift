import SwiftUI

struct KeyboardPreview: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var keyboard = ReactiveKeyboard()
    @State private var overlay = KeyboardOverlay()
    @State private var sound = PracticeSound()
    private let sample: UInt16 = 0x00
    private let modifier: UInt16 = 0x38

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Physical layout", selection: Binding(
                get: { keyboard.layout }, set: { layout in
                    overlay.reset()
                    sound.handle(.reset)
                    keyboard.select(layout)
                }
            )) {
                ForEach(KeyboardLayout.allCases, id: \.self) { layout in
                    Text(layout.rawValue).tag(layout)
                }
            }
            .pickerStyle(.segmented)

            Text("Sample legends. Click to practice with your keyboard, or use the simulation buttons below.")
                .foregroundStyle(.secondary)

            HStack {
                KeyboardPracticeArea { input in
                    sound.handle(input)
                    switch input {
                    case let .down(code, repeating):
                        keyboard.press(code, repeating: repeating)
                        overlay.press(code, repeating: repeating, layout: keyboard.layout)
                    case let .up(code):
                        keyboard.release(code)
                        overlay.release(code)
                    case .reset:
                        keyboard.reset()
                        overlay.reset()
                    }
                }
                .fixedSize()
                Toggle("Mute practice sound", isOn: $sound.isMuted)
            }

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
            Button("Simulate Capture Loss") {
                keyboard.reset()
                overlay.reset()
                sound.handle(.reset)
            }
        }
        .onChange(of: reduceMotion, initial: true) { _, value in overlay.reduceMotion = value }
        .onAppear { sound.preload() }
        .onDisappear {
            sound.handle(.reset)
            overlay.reset()
        }
    }
}

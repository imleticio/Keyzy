import SwiftUI

struct SettingsView: View {
    var body: some View {
        Form {
            LabeledContent("Global keyboard feedback", value: "Controlled from menu bar")
            Text("Use Enable Keyzy in the menu bar to turn on global visual and audio feedback. Requires Input Monitoring permission and suspends automatically on Secure Input, lock, or sleep.")
                .foregroundStyle(.secondary)
            Section("Keyboard Preview") {
                KeyboardPreview()
            }
        }
        .formStyle(.grouped)
        .frame(width: 580, height: 465)
    }
}

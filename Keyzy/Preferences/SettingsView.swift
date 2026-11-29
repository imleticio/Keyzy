import SwiftUI

struct SettingsView: View {
    var body: some View {
        Form {
            LabeledContent("Keyboard monitoring", value: "Not available yet")
            Text("This version does not monitor typing or request input permissions.")
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 400, height: 160)
    }
}

import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var statusItem: NSStatusItem?
    private var toggleItem: NSMenuItem?
    private var settingsWindow: NSWindow?
    private var isEnabled = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "Keyzy")
        item.button?.setAccessibilityLabel("Keyzy")
        item.button?.toolTip = "Keyzy"

        let menu = NSMenu()
        let toggle = menu.addItem(withTitle: "Disable Keyzy", action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.target = self
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Keyzy", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q").target = NSApp
        item.menu = menu

        toggleItem = toggle
        statusItem = item
    }

    @objc private func toggleEnabled() {
        isEnabled.toggle()
        toggleItem?.title = isEnabled ? "Disable Keyzy" : "Enable Keyzy"
    }

    @objc private func openSettings() {
        let window: NSWindow
        if let settingsWindow {
            window = settingsWindow
        } else {
            window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window.styleMask = [.titled, .closable]
            window.title = "Keyzy Settings"
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }

        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

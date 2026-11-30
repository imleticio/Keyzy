import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var statusItem: NSStatusItem?
    private var toggleItem: NSMenuItem?
    private var inputStatusItem: NSMenuItem?
    private var settingsWindow: NSWindow?
    private lazy var overlay = KeyboardOverlay()
    private lazy var sound = PracticeSound()
    private lazy var globalInput = GlobalKeyboardInput.system { [weak self] in self?.showFeedback(for: $0) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "Keyzy")
        item.button?.setAccessibilityLabel("Keyzy")
        item.button?.toolTip = "Keyzy"

        let menu = NSMenu()
        let toggle = menu.addItem(withTitle: "Enable Keyzy", action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.target = self
        let inputStatus = menu.addItem(withTitle: "Global input off", action: nil, keyEquivalent: "")
        inputStatus.isEnabled = false
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Keyzy", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q").target = NSApp
        item.menu = menu

        toggleItem = toggle
        inputStatusItem = inputStatus
        statusItem = item
        globalInput.onStateChange = { [weak self] in self?.updateInputMenu($0) }

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(self, selector: #selector(suspendInput), name: name, object: nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        globalInput.disable()
    }

    @objc private func toggleEnabled() {
        if globalInput.state == .listening { globalInput.disable() } else { globalInput.enable() }
    }

    @objc private func suspendInput(_ notification: Notification) { globalInput.suspend() }

    private func updateInputMenu(_ state: GlobalKeyboardInput.State) {
        toggleItem?.title = state == .listening ? "Disable Keyzy" : "Enable Keyzy"
        switch state {
        case .off: inputStatusItem?.title = "Global input off"
        case .listening:
            inputStatusItem?.title = "Global input on"
            sound.preload()
        case .unavailable: inputStatusItem?.title = "Global input unavailable: cannot verify session is unlocked"
        case .suspended: inputStatusItem?.title = "Global input suspended"
        case .permissionRequired: inputStatusItem?.title = "Input Monitoring permission required"
        case .tapUnavailable: inputStatusItem?.title = "Global input tap unavailable"
        }
    }

    private func showFeedback(for input: PhysicalKeyInput) {
        switch input {
        case let .down(code, repeating):
            overlay.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            overlay.press(code, repeating: repeating, layout: .ansi)
            sound.handle(.down(code, repeating: repeating))
        case let .up(code):
            overlay.release(code)
        case .reset:
            overlay.reset()
            sound.handle(.reset)
        }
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

import AppKit

@main
struct StartupSmoke {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        var unlocked: Bool? = nil
        let permitted = true
        let delegate = AppDelegate { output in
            GlobalKeyboardInput(
                unlocked: { unlocked }, secure: { false }, permitted: { permitted },
                requestPermission: {}, attach: { _ in true }, detach: {}, output: output)
        }
        app.delegate = delegate
        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.didFinishLaunchingNotification, object: app, queue: .main
        ) { _ in
            // Dispatch after all launch observers, including the application delegate.
            DispatchQueue.main.async {
                verify(app: app, delegate: delegate, setUnlocked: { unlocked = $0 })
            }
        }
        app.run()
        fail("The app exited before Quit was dispatched")
    }

    @MainActor
    static func verify(app: NSApplication, delegate: AppDelegate, setUnlocked: (Bool?) -> Void) {
        require(app.activationPolicy() == .accessory, "Keyzy must not have a Dock icon")
        require(!app.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }, "No regular window should open at launch")
        guard let statusItem = delegate.statusItem else { fail("The app delegate did not install a status item") }
        guard let button = statusItem.button else { fail("AppKit did not create the status item button") }
        guard let menu = statusItem.menu else { fail("The status item has no menu") }
        require(statusItem.isVisible && button.accessibilityLabel() == "Keyzy", "The status item must be visible and labeled")
        require(menu.items.filter { !$0.isSeparatorItem }.map(\.title) == ["Enable Keyzy", "Global input off", "Settings…", "Quit Keyzy"], "Unexpected launch menu")

        menu.performActionForItem(at: 0)
        require(menu.item(at: 0)?.title == "Enable Keyzy", "An unsafe session must not enable Keyzy")
        require(menu.item(at: 1)?.title == "Global input unavailable: cannot verify session is unlocked",
                "The menu must explain the fail-closed result")
        require(menu.item(at: 1)?.isEnabled == false, "Global input status must not be an action")

        setUnlocked(true)
        menu.performActionForItem(at: 0)
        require(menu.item(at: 0)?.title == "Disable Keyzy", "An unlocked, permitted session must enable Keyzy")
        require(menu.item(at: 1)?.title == "Global input on", "The menu must report active global input")
        menu.performActionForItem(at: 0)
        require(menu.item(at: 0)?.title == "Enable Keyzy", "Disabling must toggle back to Enable Keyzy")
        require(menu.item(at: 1)?.title == "Global input off", "Disabling must report global input off")

        let settingsIndex = menu.indexOfItem(withTitle: "Settings…")
        menu.performActionForItem(at: settingsIndex)
        guard let settings = app.windows.first(where: { $0.title == "Keyzy Settings" && $0.isVisible }) else {
            fail("Settings must open a visible window")
        }
        settings.performClose(nil)
        menu.performActionForItem(at: settingsIndex)
        require(settings.isVisible, "Settings must reopen the same window")

        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: app, queue: nil
        ) { _ in
            print("PASS: accessory launch, status menu, toggle, settings, and quit")
            fflush(stdout)
        }
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "Quit Keyzy"))
        fail("Quit must terminate the application")
    }

    static func require(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() { fail(message) }
    }

    static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
        exit(EXIT_FAILURE)
    }
}

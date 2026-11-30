# Keyzy

Keyzy is a native macOS menu-bar app. This first increment requires macOS 14 or later and does not monitor typing, request input permissions, or play audio. The Enable/Disable setting lasts for the current session.

## Build and run on Apple silicon

Use Xcode 15 or later and select the shared `Keyzy` scheme, or run from the repository root:

```sh
xcodebuild -list -project Keyzy.xcodeproj
xcodebuild -project Keyzy.xcodeproj -scheme Keyzy -configuration Debug \
  -arch arm64 -derivedDataPath DerivedData build
open DerivedData/Build/Products/Debug/Keyzy.app
```

Click the keyboard icon in the menu bar. At launch, Keyzy should have no Dock icon or open settings window. **Disable Keyzy** should switch to **Enable Keyzy**, and back on the next click. **Settings…** should open a window without adding a Dock icon. Closing the window should leave Keyzy running; **Quit Keyzy** should remove the status item.

## Synthetic keyboard preview

In **Settings… → Keyboard Preview**, switch between ANSI and ISO to see sample physical key positions. Click **Press A**, then **Press Shift** to hold both. **Repeat A** leaves both highlighted; **Release A** clears only A. **Simulate Capture Loss**, changing layout, or closing Settings clears every highlight. The preview does not read keyboard input or the current system layout, request permissions, or save key state.

Run the mapping and state smoke test from the repository root on Apple silicon:

```sh
(
  set -eu
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
  out=$(mktemp -d)
  printf 'Reactive smoke directory: %s\n' "$out"
  xcrun swiftc -target arm64-apple-macosx14.0 -warnings-as-errors \
    Keyzy/Keyboard/ReactiveKeyboard.swift Tests/ReactiveKeyboardSmoke.swift \
    -o "$out/ReactiveKeyboardSmoke"
  "$out/ReactiveKeyboardSmoke"
)
```

## Automated startup smoke test

Run this from the repository root on Apple silicon with a logged-in macOS desktop session. It needs the macOS SDK (Xcode or Command Line Tools). It packages the production app delegate, settings view, and bundle metadata with a test entry point. LaunchServices starts the test as a real accessory app, and the test dispatches the menu actions through AppKit without Accessibility or Input Monitoring permissions.

```sh
(
  set -eu
  out=$(mktemp -d)
  app="$out/KeyzySmoke.app"
  mkdir -p "$app/Contents/MacOS"
  cp Keyzy/Info.plist "$app/Contents/Info.plist"
  sdk=$(xcrun --sdk macosx --show-sdk-path)
  xcrun swiftc -sdk "$sdk" -target arm64-apple-macosx14.0 -warnings-as-errors \
    Keyzy/App/AppDelegate.swift Keyzy/Preferences/SettingsView.swift \
    Keyzy/Preferences/KeyboardPreview.swift Keyzy/Keyboard/ReactiveKeyboard.swift \
    Tests/StartupSmoke.swift -o "$app/Contents/MacOS/Keyzy"
  open -n -W --stdout "$out/stdout" --stderr "$out/stderr" "$app"
  printf 'Smoke logs: %s\n' "$out"
  grep -Fx 'PASS: accessory launch, status menu, toggle, settings, and quit' "$out/stdout"
  test ! -s "$out/stderr"
)
```

The smoke test is separate from `xcodebuild test`. It checks the runtime activation policy and menu actions; the visual checklist above also checks what appears on screen.

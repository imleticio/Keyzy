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

## Keyboard preview

In **Settings… → Keyboard Preview**, switch between ANSI and ISO to see sample physical key positions. Click **Click to focus keyboard practice** to highlight physical keys as you hold them. Losing practice, window, or app focus clears highlights and requires another click. Secure Event Input blocks practice. The preview uses transient physical keycodes, not typed text or the current system layout, and never installs a monitor, requests input permissions, or saves key state.

While practice is focused, pressing a mapped key also shows a small keyboard next to the pointer. It stays where it first appears, ignores clicks, and starts hiding after about 450 ms without a mapped key press or held-key repeat. The fade takes about 180 ms and is skipped when Reduce Motion is on. Losing practice focus or receiving a capture reset hides it immediately. Nothing appears while typing outside the practice area.

The simulation buttons still work without focusing the practice area. Click **Press A**, then **Press Shift** to hold both. **Repeat A** leaves both highlighted; **Release A** clears only A. **Simulate Capture Loss**, changing layout, or closing Settings clears every highlight.

For a visual check, verify typing does not highlight anything before the click, then hold two keys and release them separately. Move focus to another control, switch apps, and close/reopen Settings; verify each clears highlights and typing stays inactive until the next click. Check that Command-Tab and other system shortcuts still work.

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

Run the focused responder smoke with synthetic events (no real desktop activation or input permissions):

```sh
set -eu
out=$(mktemp -d)
printf 'Practice smoke directory: %s\n' "$out"
xcrun swiftc -target arm64-apple-macosx14.0 -warnings-as-errors \
  Keyzy/Keyboard/ReactiveKeyboard.swift Keyzy/Preferences/KeyboardPracticeArea.swift \
  Tests/KeyboardPracticeSmoke.swift -o "$out/KeyboardPracticeSmoke"
"$out/KeyboardPracticeSmoke"
```

For the overlay visual check, try the practice area with the pointer near each screen edge and on a second display arranged left of or below the primary display. Verify that the overlay stays inside that display’s usable area, leaves the pointer clear at appearance, and does not move when the pointer moves. Check that typing stays in practice, clicks pass through the overlay, and a focus change hides it immediately. Repeat with Reduce Motion on to check that it hides without fading.

Run the deterministic overlay smoke from the repository root:

```sh
( set -eu; export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer; out=$(mktemp -d); printf 'Overlay smoke directory: %s\n' "$out"; xcrun swiftc -target arm64-apple-macosx14.0 -warnings-as-errors Keyzy/Keyboard/ReactiveKeyboard.swift Keyzy/Overlay/KeyboardOverlay.swift Tests/KeyboardOverlaySmoke.swift -o "$out/KeyboardOverlaySmoke"; "$out/KeyboardOverlaySmoke" )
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
    Keyzy/Preferences/KeyboardPreview.swift Keyzy/Preferences/KeyboardPracticeArea.swift \
    Keyzy/Keyboard/ReactiveKeyboard.swift Keyzy/Overlay/KeyboardOverlay.swift \
    Tests/StartupSmoke.swift -o "$app/Contents/MacOS/Keyzy"
  open -n -W --stdout "$out/stdout" --stderr "$out/stderr" "$app"
  printf 'Smoke logs: %s\n' "$out"
  grep -Fx 'PASS: accessory launch, status menu, toggle, settings, and quit' "$out/stdout"
  test ! -s "$out/stderr"
)
```

The smoke test is separate from `xcodebuild test`. It checks the runtime activation policy and menu actions; the visual checklist above also checks what appears on screen.

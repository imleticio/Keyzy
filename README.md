# Keyzy

Keyzy is a native macOS menu-bar app for macOS 14 or later. Global visual and audio feedback starts off and must be enabled manually from the menu bar (**Enable Keyzy**). Once Input Monitoring is granted, typing in any app shows the floating miniature keyboard near the pointer and plays the Creamy sound. The existing overlay and Creamy sound also remain available in focused keyboard practice under **Settings…**.

## Build and run on Apple silicon

Use Xcode 15 or later and select the shared `Keyzy` scheme, or run from the repository root:

```sh
xcodebuild -list -project Keyzy.xcodeproj
xcodebuild -project Keyzy.xcodeproj -scheme Keyzy -configuration Debug \
  -arch arm64 -derivedDataPath DerivedData build
open DerivedData/Build/Products/Debug/Keyzy.app
```

Click the keyboard icon in the menu bar. At launch, Keyzy has no Dock icon or open settings window. Click **Enable Keyzy** to activate global keyboard feedback; if Input Monitoring has not been granted yet, macOS prompts for permission in **System Settings → Privacy & Security → Input Monitoring**. **Settings…** opens a window without adding a Dock icon. Closing the window leaves Keyzy running; **Quit Keyzy** removes the status item.

## Global input: safety boundary and synthetic checks

- The input pipeline uses a Quartz session `CGEventTap` in `listenOnly` mode, with native Input Monitoring preflight and no Accessibility fallback or per-app integration. It returns the original event unchanged. Only physical key identity, direction, repeat, and modifier state are used. The short-lived handoff to the main queue is capped at 32 actions; Keyzy does not keep a keystroke history, read text, log keys, persist keys, or send them over the network.
- Activation and event handling check `CGSessionCopyCurrentDictionary()` for an active on-console logged-in session (`kCGSessionOnConsoleKey` and `kCGSessionLoginDoneKey` both `true`), treat `CGSSessionScreenIsLocked == true` as locked (and fail closed if the session dictionary is missing or the lock flag is malformed), require Secure Event Input off, and require Input Monitoring permission. On macOS, `CGSSessionScreenIsLocked` is omitted while the desktop is unlocked and set to `true` while locked.
- The distributed screen-lock notice (`com.apple.screenIsLocked`) and AppKit's protected-data-unavailable notice stop feedback when received, as do sleep, display sleep, session deactivation, tap disablement, and queue overflow. Suspension discards pending actions, clears the overlay, and stops Creamy. There is no background polling or automatic reactivation after an unlock, wake, or session change.
- Neither the session snapshot nor the notices are synchronized with keyboard event delivery. [Secure Event Input](https://developer.apple.com/library/archive/technotes/tn2150/_index.html) and protected-data availability are not screen-lock indicators. This is a best-effort strategy, not a guarantee against every transition race. On the target Mac (macOS 26.5), a 180-second live count-only diagnostic recorded 55 desktop events, 0 during lock transition, 0 while locked, 0 while locked with Secure Input active, and 45 after unlock, with one lock and one unlock notice.

Run the pipeline smoke with fake permission, tap and session state. It constructs synthetic `CGEvent` values in process; it does not post them to macOS or read live typing:

```sh
out=$(mktemp -d)
xcrun swiftc -target arm64-apple-macosx14.0 -warnings-as-errors \
  Keyzy/Input/GlobalKeyboardInput.swift Tests/GlobalKeyboardInputSmoke.swift -o "$out/global-input"
"$out/global-input"
```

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

## Practice sound

In the focused keyboard practice area, a new key press plays a short, creamy-style linear switch hit. Releases, held-key repeats, and simulation buttons are silent. **Mute practice sound**, losing focus, or resetting practice stops pending playback. Mute is not saved. There is no global audio activation.

`Keyzy/Audio/CreamyPracticeHit.wav` is adapted from `audio.ogg` in [ASMR KEYBOARD by Angel Lozano](https://mechvibes.com/sound-packs/asmr-keyboard-2), listed as **CC0** on the pack page. This is a generic linear switch recording, not a verified Purple switch recording. Keyzy uses a single 50 ms excerpt (0.836–0.886 s), with 1 ms fade-in, 5 ms fade-out, and −4.8 dB gain before downmixing to 48 kHz mono 16-bit PCM WAV (about −15 dBFS peak). FFmpeg is only used to prepare the asset; it is not an app dependency.

Run the practice sound smoke from the repository root on Apple silicon. It uses fake playback and decodes the real WAV without playing it:

```sh
( set -eu; export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer; out=$(mktemp -d); printf 'Sound smoke directory: %s\n' "$out"; xcrun swiftc -target arm64-apple-macosx14.0 -warnings-as-errors Keyzy/Preferences/KeyboardPracticeArea.swift Keyzy/Audio/PracticeSound.swift Tests/PracticeSoundSmoke.swift -o "$out/PracticeSoundSmoke"; "$out/PracticeSoundSmoke" Keyzy/Audio/CreamyPracticeHit.wav )
```

## Automated startup smoke test

Run this from the repository root on Apple silicon with a logged-in macOS desktop session. It needs the macOS SDK (Xcode or Command Line Tools). It packages the production app delegate, settings view, and bundle metadata with a test entry point. LaunchServices starts the test as a real accessory app, and the test dispatches the menu actions through AppKit without Accessibility or Input Monitoring permissions.

```sh
(
  set -eu
  out=$(mktemp -d)
  app="$out/KeyzySmoke.app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp Keyzy/Info.plist "$app/Contents/Info.plist"
  cp Keyzy/Audio/CreamyPracticeHit.wav "$app/Contents/Resources/"
  sdk=$(xcrun --sdk macosx --show-sdk-path)
  xcrun swiftc -sdk "$sdk" -target arm64-apple-macosx14.0 -warnings-as-errors \
    Keyzy/App/AppDelegate.swift Keyzy/Input/GlobalKeyboardInput.swift Keyzy/Preferences/SettingsView.swift \
    Keyzy/Preferences/KeyboardPreview.swift Keyzy/Preferences/KeyboardPracticeArea.swift \
    Keyzy/Keyboard/ReactiveKeyboard.swift Keyzy/Overlay/KeyboardOverlay.swift \
    Keyzy/Audio/PracticeSound.swift Tests/StartupSmoke.swift -o "$app/Contents/MacOS/Keyzy"
  open -n -W --stdout "$out/stdout" --stderr "$out/stderr" "$app"
  printf 'Smoke logs: %s\n' "$out"
  grep -Fx 'PASS: accessory launch, status menu, toggle, settings, and quit' "$out/stdout"
  test ! -s "$out/stderr"
)
```

The smoke test is separate from `xcodebuild test`. It checks the runtime activation policy and menu actions; the visual checklist above also checks what appears on screen.

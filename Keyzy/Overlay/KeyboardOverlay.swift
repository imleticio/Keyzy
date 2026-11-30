import AppKit
import SwiftUI
import QuartzCore

// All coordinates are in AppKit screen points, not backing pixels.
enum KeyboardOverlayGeometry {
    static func frame(size: CGSize, pointer: CGPoint, visible: CGRect) -> CGRect? {
        guard size.width > 0, size.height > 0,
              visible.width >= size.width, visible.height >= size.height else { return nil }
        let gap: CGFloat = 16
        let right = pointer.x + gap
        let below = pointer.y - gap - size.height
        let candidates = [CGPoint(x: right, y: below), CGPoint(x: right, y: pointer.y + gap),
                          CGPoint(x: pointer.x - gap - size.width, y: below)]
        let clearance = CGRect(x: pointer.x - gap, y: pointer.y - gap, width: 2 * gap, height: 2 * gap)
        for candidate in candidates {
            let origin = CGPoint(x: min(max(candidate.x, visible.minX), visible.maxX - size.width),
                                 y: min(max(candidate.y, visible.minY), visible.maxY - size.height))
            let frame = CGRect(origin: origin, size: size)
            if frame.intersection(clearance).isEmpty { return frame }
        }
        return nil
    }
}

@MainActor
final class KeyboardOverlaySession {
    typealias Schedule = (TimeInterval, @escaping @MainActor () -> Void) -> () -> Void
    private static let idleDelay: TimeInterval = 0.45
    private enum Phase { case hidden, visible, fading }
    private var phase = Phase.hidden
    private var keyboard = ReactiveKeyboard()
    private var generation = 0
    private var cancel: (() -> Void)?
    private let schedule: Schedule
    private let reduceMotion: () -> Bool
    private let present: (ReactiveKeyboard) -> Bool
    private let update: (ReactiveKeyboard) -> Void
    private let fade: (TimeInterval) -> Void
    private let hide: () -> Void

    init(schedule: @escaping Schedule, reduceMotion: @escaping () -> Bool,
         present: @escaping (ReactiveKeyboard) -> Bool, update: @escaping (ReactiveKeyboard) -> Void,
         fade: @escaping (TimeInterval) -> Void, hide: @escaping () -> Void) {
        self.schedule = schedule
        self.reduceMotion = reduceMotion
        self.present = present
        self.update = update
        self.fade = fade
        self.hide = hide
    }

    func press(_ code: UInt16, repeating: Bool, layout: KeyboardLayout) {
        if keyboard.layout != layout {
            reset()
            keyboard.select(layout)
        }
        let hadKey = keyboard.pressed.contains(code)
        keyboard.press(code, repeating: repeating)
        guard keyboard.pressed.contains(code) else { return }
        if phase == .hidden {
            guard present(keyboard) else { keyboard.reset(); return }
        } else if phase == .fading || !hadKey {
            update(keyboard)
        }
        phase = .visible
        after(Self.idleDelay) { session in
            if session.reduceMotion() {
                session.reset()
            } else {
                let duration = 0.18
                session.phase = .fading
                session.fade(duration)
                session.after(duration) { $0.reset() }
            }
        }
    }

    func release(_ code: UInt16) {
        guard keyboard.pressed.contains(code) else { return }
        keyboard.release(code)
        if phase == .visible { update(keyboard) }
    }

    func reset() {
        invalidate()
        keyboard.reset()
        if phase != .hidden { hide() }
        phase = .hidden
    }

    private func invalidate() {
        generation += 1
        cancel?()
        cancel = nil
    }

    private func after(_ delay: TimeInterval, _ action: @escaping (KeyboardOverlaySession) -> Void) {
        invalidate()
        let token = generation
        cancel = schedule(delay) { [weak self] in
            guard let self, self.generation == token else { return }
            self.cancel = nil
            action(self)
        }
    }
}

@MainActor
final class KeyboardOverlay {
    var reduceMotion = false {
        didSet { content.setReduceMotion(reduceMotion) }
    }
    private var panel: KeyboardOverlayPanel?
    private let content = KeyboardOverlayContent()

    private lazy var session = KeyboardOverlaySession(schedule: Self.schedule,
        reduceMotion: { [weak self] in self?.reduceMotion ?? true },
        present: { [weak self] in self?.present($0) ?? false },
        update: { [weak self] in self?.content.show($0) },
        fade: { [weak self] duration in
            self?.content.beginClosing(duration: duration)
        }, hide: { [weak self] in
            self?.panel?.orderOut(nil)
            self?.content.clear()
        })

    func press(_ code: UInt16, repeating: Bool, layout: KeyboardLayout) {
        session.press(code, repeating: repeating, layout: layout)
    }

    func release(_ code: UInt16) { session.release(code) }
    func reset() { session.reset() }

    private func present(_ keyboard: ReactiveKeyboard) -> Bool {
        let pointer = NSEvent.mouseLocation
        let size = KeyboardOverlayAppearance.panelSize
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }),
              let frame = KeyboardOverlayGeometry.frame(size: size, pointer: pointer, visible: screen.visibleFrame)
        else { return false }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        content.show(keyboard, entering: true)
        panel.setFrame(frame, display: false)
        panel.orderFrontRegardless()
        if let view = panel.contentView { content.startDisplayLink(on: view) }
        return true
    }

    private func makePanel() -> KeyboardOverlayPanel {
        let panel = KeyboardOverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                         backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.level = .floating
        panel.contentView = NSHostingView(rootView: MiniatureKeyboard(content: content))
        return panel
    }

    private static func schedule(_ delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> () -> Void {
        let task = Task { @MainActor in
            do {
                try await Task.sleep(for: .seconds(delay))
                action()
            } catch is CancellationError {
                // A newer input event or reset superseded this timer.
            }
        }
        return { task.cancel() }
    }
}

private final class KeyboardOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class KeyboardOverlayContent: NSObject, ObservableObject {
    private var displayLink: CADisplayLink?
    @Published private(set) var frameTime = CACurrentMediaTime()
    @Published private(set) var reduceMotion = false
    @Published private(set) var keyboard = ReactiveKeyboard()
    @Published private(set) var wave = KeyboardLightWave()
    @Published private(set) var entranceStart: TimeInterval?
    @Published private(set) var exit: (start: TimeInterval, duration: TimeInterval)?

    func show(_ keyboard: ReactiveKeyboard, entering: Bool = false) {
        withTransaction(Transaction(animation: nil)) {
            let now = CACurrentMediaTime()
            if entering { entranceStart = now }
            wave.update(held: keyboard.pressed, at: now)
            self.keyboard = keyboard
            exit = nil
            refresh(at: now)
        }
    }

    func beginClosing(duration: TimeInterval) {
        let now = CACurrentMediaTime()
        exit = (now, duration)
        refresh(at: now)
    }

    func setReduceMotion(_ enabled: Bool) {
        reduceMotion = enabled
        refresh(at: CACurrentMediaTime())
    }

    func startDisplayLink(on view: NSView) {
        let link = view.displayLink(target: self, selector: #selector(displayTick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        displayLink = link
        refresh(at: CACurrentMediaTime())
        link.add(to: .main, forMode: .common)
    }

    @objc private func displayTick(_ link: CADisplayLink) {
        refresh(at: link.targetTimestamp)
    }

    private func refresh(at time: TimeInterval) {
        frameTime = time
        let animating = entranceStart.map { time - $0 < KeyboardOverlayEntrance.duration } ?? false
        displayLink?.isPaused = reduceMotion || entranceStart == nil || !(animating || exit != nil || wave.needsFrames(at: time))
    }

    func clear() {
        displayLink?.invalidate()
        displayLink = nil
        withTransaction(Transaction(animation: nil)) {
            keyboard.reset()
            wave.reset()
            entranceStart = nil
            exit = nil
        }
    }
}

enum KeyboardOverlayAppearance {
    static let keyboardSize = CGSize(width: 320, height: 118)
    static let shadowInset: CGFloat = 24
    static let panelSize = CGSize(width: keyboardSize.width + 2 * shadowInset,
                                 height: keyboardSize.height + 2 * shadowInset)

    static func keyGray(strength: Double) -> Double {
        0.19 + 0.30 * strength
    }
}

enum KeyboardOverlayEntrance {
    static let duration: TimeInterval = 0.22
    typealias Pose = (scale: CGFloat, opacity: Double, blur: CGFloat)
    static func exit(elapsed: TimeInterval, duration: TimeInterval) -> Pose {
        let t = min(1, max(0, elapsed / duration))
        let progress = t * t * (3 - 2 * t)
        // Keep the contraction visible instead of fading before it can be seen.
        return (1 - 0.78 * progress, 1 - t * t, 3 * progress)
    }

    static func sample(elapsed: TimeInterval, reduceMotion: Bool) -> Pose {
        guard !reduceMotion else { return (1, 1, 0) }
        let t = min(1, max(0, elapsed / duration))
        let remaining = 1 - t
        let progress = 1 - remaining * remaining * remaining
        return (0.88 + 0.12 * progress, progress, 5 * (1 - progress))
    }
}

// One transient envelope per rendered key, not a sequence of input events.
struct KeyboardLightWave {
    private struct Pulse {
        let start: TimeInterval
        var release: TimeInterval?
    }

    private var pulses: [UInt16: Pulse] = [:]
    var isEmpty: Bool { pulses.isEmpty }

    mutating func update(held: Set<UInt16>, at time: TimeInterval) {
        pulses = pulses.filter { $0.value.release.map { time - $0 < 0.4 } ?? true }
        for code in pulses.keys where !held.contains(code) && pulses[code]?.release == nil {
            pulses[code]?.release = time
        }
        for code in held where pulses[code] == nil || pulses[code]?.release != nil {
            pulses[code] = Pulse(start: time, release: nil)
        }
    }

    mutating func reset() { pulses.removeAll() }

    func needsFrames(at time: TimeInterval) -> Bool {
        // A held wave settles after its furthest arrival and ramp; a release can leave a longer tail.
        pulses.values.contains { pulse in
            if let release = pulse.release { return time - release < 0.4 }
            return time - pulse.start < 0.22
        }
    }

    func isActive(_ code: UInt16, at time: TimeInterval) -> Bool {
        guard let pulse = pulses[code] else { return false }
        return pulse.release.map { time - $0 < 0.4 } ?? true
    }

    func strength(from code: UInt16, distance: CGFloat, direct: Bool, at time: TimeInterval) -> Double {
        guard let pulse = pulses[code] else { return 0 }
        let arrival = direct ? pulse.start : pulse.start + 0.024 + 0.15 * distance
        let ramp = direct ? 1 : max(0, min(1, (time - arrival) / 0.045))
        guard let release = pulse.release else { return ramp }
        let tailStart = direct ? release : max(release, arrival + 0.055)
        let tail = max(0, 1 - max(0, time - tailStart) / (direct ? 0.10 : 0.15))
        return ramp * tail
    }
}

enum KeyboardOverlayLighting {
    struct Key: Identifiable {
        let id: UInt16
        let frame: CGRect
    }

    static let gap: CGFloat = 2
    static let inset: CGFloat = 6

    static func rows(in size: CGSize, layout: KeyboardLayout) -> [[Key]] {
        // The floating preview omits the function row; the practice layout still includes it.
        let rows = layout.rows.dropFirst()
        let height = max(1, (size.height - 2 * inset - CGFloat(rows.count - 1) * gap) / CGFloat(rows.count))
        return rows.enumerated().map { index, row -> [Key] in
            let units = row.reduce(CGFloat(0)) { $0 + widthUnits(for: $1.code) }
            let available = max(1, size.width - 2 * inset - CGFloat(row.count - 1) * gap)
            let unit = available / units
            var x = inset
            return row.map { key in
                let width = unit * widthUnits(for: key.code)
                let frame = CGRect(x: x, y: inset + CGFloat(index) * (height + gap), width: width, height: height)
                x += width + gap
                return Key(id: key.code, frame: frame)
            }
        }
    }

    static func intensities(for keys: [Key], held: Set<UInt16>,
                            wave: KeyboardLightWave? = nil, at time: TimeInterval = 0) -> [UInt16: Double] {
        if wave?.isEmpty == true || (wave == nil && held.isEmpty) { return [:] }
        let sources = keys.filter { key in
            held.contains(key.id) || wave?.isActive(key.id, at: time) == true
        }
        return Dictionary(uniqueKeysWithValues: keys.map { key in
            if held.contains(key.id) { return (key.id, 1) }
            // Measure the gap between caps so wide keys illuminate neighbors at both ends.
            let falloff = sources.map { source -> CGFloat in
                if key.id == source.id {
                    return wave?.strength(from: source.id, distance: 0, direct: true, at: time) ?? 1
                }
                let a = key.frame
                let b = source.frame
                let dx = max(0, a.minX - b.maxX, b.minX - a.maxX)
                let dy = max(0, a.minY - b.maxY, b.minY - a.maxY)
                let distance = hypot(dx / (a.height * 3.8), dy / (a.height * 3.3))
                let edge = min(1, max(0, (distance - 0.56) / 0.44))
                let feather = 1 - edge * edge * (3 - 2 * edge)
                guard feather > 0 else { return 0 }
                let arrival = wave?.strength(from: source.id, distance: distance, direct: false, at: time) ?? 1
                return arrival * feather * (0.29 - 0.06 * min(1, distance))
            }.max() ?? 0
            return (key.id, Double(falloff))
        })
    }

    private static func widthUnits(for code: UInt16) -> CGFloat {
        switch code {
        case 0x31: 5 // Space
        case 0x24, 0x38, 0x3C: 2.1 // Return and Shift
        case 0x30, 0x33, 0x39: 1.55 // Tab, Delete, and Caps Lock
        case 0x36, 0x37: 1.25 // Command
        default: 1
        }
    }
}

private struct MiniatureKeyboard: View {
    @ObservedObject var content: KeyboardOverlayContent

    private struct Cap {
        let key: KeyboardOverlayLighting.Key
        let fill: Path
        let border: Path

        init(_ key: KeyboardOverlayLighting.Key) {
            self.key = key
            fill = Path(roundedRect: key.frame, cornerRadius: 2)
            border = Path(roundedRect: key.frame.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 1.5)
        }
    }

    private static let ansi = caps(for: .ansi)
    private static let iso = caps(for: .iso)

    private static func caps(for layout: KeyboardLayout) -> [Cap] {
        KeyboardOverlayLighting.rows(in: KeyboardOverlayAppearance.keyboardSize, layout: layout)
            .flatMap { $0.map(Cap.init) }
    }

    var body: some View {
        let size = KeyboardOverlayAppearance.keyboardSize
        let caps = content.keyboard.layout == .ansi ? Self.ansi : Self.iso
        let time = content.frameTime
        let reduced = content.reduceMotion
        let entrance = KeyboardOverlayEntrance.sample(elapsed: content.entranceStart.map { time - $0 } ?? 1,
                                                      reduceMotion: reduced)
        let pose = content.exit.map { transition in
            reduced ? (scale: CGFloat(1), opacity: 0.0, blur: CGFloat(0))
                : KeyboardOverlayEntrance.exit(elapsed: time - transition.start, duration: transition.duration)
        } ?? entrance
        let light = KeyboardOverlayLighting.intensities(for: caps.map(\.key), held: content.keyboard.pressed,
            wave: reduced ? nil : content.wave, at: time)

        Canvas { context, _ in
            for cap in caps {
                let strength = light[cap.key.id, default: 0]
                context.fill(cap.fill, with: .color(Color(white: KeyboardOverlayAppearance.keyGray(strength: strength))))
                // Let the fill carry the light; keep the key outline quiet even when pressed.
                context.stroke(cap.border, with: .color(.white.opacity(0.07)))
            }
        }
        .frame(width: size.width, height: size.height)
        .background {
            RoundedRectangle(cornerRadius: 9)
                .fill(Color(white: 0.08))
                .shadow(color: .black.opacity(0.56), radius: 9, x: 0, y: 5)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 9).strokeBorder(Color.white.opacity(0.10))
        }
        .scaleEffect(pose.scale)
        .blur(radius: pose.blur)
        .opacity(content.entranceStart == nil ? 0 : pose.opacity)
        .padding(KeyboardOverlayAppearance.shadowInset)
        .accessibilityHidden(true)
    }
}

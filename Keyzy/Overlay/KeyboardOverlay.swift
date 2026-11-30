import AppKit
import SwiftUI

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
        after(2) { session in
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
    var reduceMotion = false
    private var panel: KeyboardOverlayPanel?
    private let content = KeyboardOverlayContent()

    private lazy var session = KeyboardOverlaySession(schedule: Self.schedule,
        reduceMotion: { [weak self] in self?.reduceMotion ?? true },
        present: { [weak self] in self?.present($0) ?? false },
        update: { [weak self] in self?.content.show($0) },
        fade: { [weak self] duration in
            withAnimation(.easeOut(duration: duration)) { self?.content.opacity = 0 }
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
        let size = CGSize(width: 320, height: 142)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }),
              let frame = KeyboardOverlayGeometry.frame(size: size, pointer: pointer, visible: screen.visibleFrame)
        else { return false }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        content.show(keyboard)
        panel.setFrame(frame, display: false)
        panel.orderFront(nil)
        return true
    }

    private func makePanel() -> KeyboardOverlayPanel {
        let panel = KeyboardOverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                         backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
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
private final class KeyboardOverlayContent: ObservableObject {
    @Published private(set) var keyboard = ReactiveKeyboard()
    @Published var opacity = 0.0

    func show(_ keyboard: ReactiveKeyboard) {
        withTransaction(Transaction(animation: nil)) {
            self.keyboard = keyboard
            opacity = 1
        }
    }

    func clear() {
        withTransaction(Transaction(animation: nil)) {
            keyboard.reset()
            opacity = 0
        }
    }
}

private struct MiniatureKeyboard: View {
    @ObservedObject var content: KeyboardOverlayContent

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(content.keyboard.layout.rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 3) {
                    ForEach(row) { key in
                        let held = content.keyboard.pressed.contains(key.code)
                        Text(key.legend)
                            .font(.system(size: 8, weight: .medium, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: key.code == 0x31 ? 44 : 18, height: 17)
                            .foregroundStyle(held ? Color.white : Color.primary)
                            .background(held ? Color.accentColor : Color.primary.opacity(0.10),
                                        in: RoundedRectangle(cornerRadius: 3))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .opacity(content.opacity)
        .accessibilityHidden(true)
    }
}

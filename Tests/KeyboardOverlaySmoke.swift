import CoreGraphics
import Foundation
import Darwin

@MainActor
private final class ManualScheduler {
    struct Job {
        let time: TimeInterval
        let action: @MainActor () -> Void
    }

    private(set) var now: TimeInterval = 0
    private var jobs: [Job] = []

    func schedule(_ delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> () -> Void {
        jobs.append(Job(time: now + delay, action: action))
        // Deliver even cancelled jobs to exercise the controller's stale-work guard.
        return {}
    }

    func advance(to time: TimeInterval) {
        while let index = jobs.indices.min(by: { jobs[$0].time < jobs[$1].time }), jobs[index].time <= time {
            let job = jobs.remove(at: index)
            now = job.time
            job.action()
        }
        now = time
    }
}

@main
struct KeyboardOverlaySmoke {
    @MainActor
    static func main() {
        let size = KeyboardOverlayAppearance.keyboardSize
        precondition(size.width / size.height > 2.65)
        let idleGray = KeyboardOverlayAppearance.keyGray(strength: 0)
        let neighborGray = KeyboardOverlayAppearance.keyGray(strength: 0.29)
        let pressedGray = KeyboardOverlayAppearance.keyGray(strength: 1)
        precondition(idleGray < neighborGray && neighborGray < pressedGray)
        precondition((0.42...0.52).contains(pressedGray))
        let visible = CGRect(x: -1000, y: -750, width: 1000, height: 726)
        for point in [CGPoint(x: -995, y: -745), CGPoint(x: -1, y: -25),
                      CGPoint(x: -500, y: -400), CGPoint(x: -1, y: -2)] {
            guard let frame = KeyboardOverlayGeometry.frame(size: size, pointer: point, visible: visible) else {
                FileHandle.standardError.write(Data("FAIL: expected placement on negative-origin display at \(point)\n".utf8))
                exit(1)
            }
            precondition(visible.contains(frame) && frame.size == size)
            precondition(!frame.intersects(CGRect(x: point.x - 11, y: point.y - 11, width: 22, height: 22)))
        }
        precondition(KeyboardOverlayGeometry.frame(size: size, pointer: .zero,
                                                    visible: CGRect(x: 0, y: 0, width: 100, height: 100)) == nil)

        for layout in KeyboardLayout.allCases {
            let rows = KeyboardOverlayLighting.rows(in: size, layout: layout)
            precondition(rows.count == 5)
            precondition(rows.map { $0.map(\.id) } == layout.rows.dropFirst().map { $0.map(\.code) })
            let bounds = CGRect(origin: .zero, size: size)
            for row in rows {
                precondition(row.allSatisfy { $0.frame.minY == row.first?.frame.minY && bounds.contains($0.frame) })
                for (left, right) in zip(row, row.dropFirst()) {
                    precondition(left.frame.maxX < right.frame.minX)
                }
            }
            let keys = rows.flatMap { $0 }
            let intensities = KeyboardOverlayLighting.intensities(for: keys, held: [0x00])
            precondition(intensities[0x00] == 1)
            precondition(intensities[0x01, default: 0] > 0)
            precondition(intensities[0x0C, default: 0] > 0)
            precondition(intensities[0x01, default: 0] > intensities[0x02, default: 0])
            precondition(intensities[0x7C, default: 0] == 0)
            // Reference: T brightens a broad patch across the number, letter and space rows.
            let t = KeyboardOverlayLighting.intensities(for: keys, held: [0x11])
            precondition(t[0x11] == 1)
            for code: UInt16 in [0x14, 0x1C, 0x0D, 0x22, 0x05, 0x09, 0x31] {
                precondition(t[code, default: 0] >= 0.12, "Reference neighbor \(code) should be visibly lit")
            }
            precondition(t[0x0E, default: 0] > t[0x0C, default: 0])
            precondition(t[0x33, default: 0] == 0 && t[0x7C, default: 0] == 0)
            var wave = KeyboardLightWave()
            wave.update(held: [0x11], at: 0)
            let onset = KeyboardOverlayLighting.intensities(for: keys, held: [0x11], wave: wave, at: 0)
            precondition(onset[0x11] == 1 && onset[0x10, default: 0] == 0)
            let early = KeyboardOverlayLighting.intensities(for: keys, held: [0x11], wave: wave, at: 0.055)
            precondition(early[0x10, default: 0] > 0 && early[0x1C, default: 0] == 0)
            wave.update(held: [], at: 0.025)
            let late = KeyboardOverlayLighting.intensities(for: keys, held: [], wave: wave, at: 0.19)
            precondition(late[0x1C, default: 0] > 0 && late[0x7C, default: 0] == 0)
            precondition(KeyboardOverlayLighting.intensities(for: keys, held: [], wave: wave, at: 0.6).values.allSatisfy { $0 == 0 })
            precondition(wave.needsFrames(at: 0.19) && !wave.needsFrames(at: 0.6))
            wave.reset()
            precondition(!wave.needsFrames(at: 0.19))
            precondition(KeyboardOverlayLighting.intensities(for: keys, held: [], wave: wave, at: 0.19).isEmpty)
            let chord = KeyboardOverlayLighting.intensities(for: keys, held: [0x00, 0x01])
            precondition(chord[0x00] == 1 && chord[0x01] == 1)
            precondition(KeyboardOverlayLighting.intensities(for: keys, held: []).isEmpty)
        }

        let initial = KeyboardOverlayEntrance.sample(elapsed: 0, reduceMotion: false)
        let emerging = KeyboardOverlayEntrance.sample(elapsed: 0.07, reduceMotion: false)
        let settled = KeyboardOverlayEntrance.sample(elapsed: 0.25, reduceMotion: false)
        precondition(initial.scale < emerging.scale && emerging.scale < settled.scale)
        precondition(initial.opacity < emerging.opacity && emerging.opacity < settled.opacity)
        precondition(settled.scale == 1 && settled.opacity == 1)
        let reducedEntrance = KeyboardOverlayEntrance.sample(elapsed: 0, reduceMotion: true)
        precondition(reducedEntrance.scale == 1 && reducedEntrance.opacity == 1)

        precondition(initial.blur > emerging.blur && emerging.blur > settled.blur && settled.blur == 0)
        precondition(reducedEntrance.blur == 0)
        let closingStart = KeyboardOverlayEntrance.exit(elapsed: 0, duration: 0.18)
        let closingMiddle = KeyboardOverlayEntrance.exit(elapsed: 0.09, duration: 0.18)
        let closingEnd = KeyboardOverlayEntrance.exit(elapsed: 0.18, duration: 0.18)
        precondition(closingStart.scale == 1 && closingStart.opacity == 1 && closingStart.blur == 0)
        precondition(closingMiddle.scale < 0.8 && closingMiddle.opacity > 0.6)
        precondition(closingEnd.scale < closingMiddle.scale && closingEnd.opacity == 0)
        precondition(closingEnd.blur > closingMiddle.blur && closingMiddle.blur > closingStart.blur)
        let artwork = KeyboardOverlayAppearance.keyboardSize
        let envelope = KeyboardOverlayAppearance.panelSize
        precondition(envelope.width == artwork.width + 2 * KeyboardOverlayAppearance.shadowInset)
        precondition(envelope.height == artwork.height + 2 * KeyboardOverlayAppearance.shadowInset)
        precondition(KeyboardOverlayGeometry.frame(size: envelope, pointer: CGPoint(x: -500, y: -400), visible: visible)
            .map { visible.contains($0) } == true)

        let clock = ManualScheduler()
        var events: [String] = []
        var reduced = false
        let overlay = KeyboardOverlaySession(schedule: clock.schedule, reduceMotion: { reduced },
            present: { keyboard in events.append("show:\(keyboard.layout.rawValue):\(keyboard.pressed.sorted())"); return true },
            update: { keyboard in events.append("update:\(keyboard.pressed.sorted())") },
            fade: { _ in events.append("fade") }, hide: { events.append("hide") })

        overlay.press(0xFF, repeating: false, layout: .iso)
        overlay.press(0x00, repeating: true, layout: .iso)
        overlay.release(0x00)
        precondition(events.isEmpty)
        overlay.press(0x00, repeating: false, layout: .iso)
        precondition(events == ["show:ISO:[0]"])
        clock.advance(to: 0.30)
        overlay.press(0x00, repeating: true, layout: .iso)
        overlay.release(0x00)
        clock.advance(to: 0.74)
        precondition(events == ["show:ISO:[0]", "update:[]"])
        clock.advance(to: 0.75)
        precondition(events.last == "fade", "Exit should start 450 ms after the last input")
        overlay.press(0x38, repeating: false, layout: .iso)
        clock.advance(to: 1.0)
        precondition(events.suffix(2) == ["fade", "update:[56]"])
        overlay.reset()
        precondition(events.last == "hide")
        clock.advance(to: 6)
        precondition(events.filter { $0 == "hide" }.count == 1)

        reduced = true
        overlay.press(0x00, repeating: false, layout: .iso)
        precondition(events.last == "show:ISO:[0]")
        clock.advance(to: 6.45)
        precondition(events.suffix(2) == ["show:ISO:[0]", "hide"])
        reduced = false
        overlay.press(0x00, repeating: false, layout: .iso)
        clock.advance(to: 6.91)
        precondition(events.last == "fade")
        clock.advance(to: 7.07)
        precondition(events.last == "fade")
        clock.advance(to: 7.09)
        precondition(events.suffix(2) == ["fade", "hide"])
        print("PASS: overlay geometry, idle timing, fade, reset, and reduced motion")
    }
}

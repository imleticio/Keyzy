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
        let size = CGSize(width: 320, height: 142)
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
        clock.advance(to: 1)
        overlay.press(0x00, repeating: true, layout: .iso)
        overlay.release(0x00)
        clock.advance(to: 2.99)
        precondition(events == ["show:ISO:[0]", "update:[]"])
        clock.advance(to: 3)
        precondition(events.last == "fade")
        overlay.press(0x38, repeating: false, layout: .iso)
        clock.advance(to: 3.5)
        precondition(events.suffix(2) == ["fade", "update:[56]"])
        overlay.reset()
        precondition(events.last == "hide")
        clock.advance(to: 6)
        precondition(events.filter { $0 == "hide" }.count == 1)

        reduced = true
        overlay.press(0x00, repeating: false, layout: .iso)
        precondition(events.last == "show:ISO:[0]")
        clock.advance(to: 8)
        precondition(events.suffix(2) == ["show:ISO:[0]", "hide"])
        reduced = false
        overlay.press(0x00, repeating: false, layout: .iso)
        clock.advance(to: 10)
        precondition(events.last == "fade")
        clock.advance(to: 10.5)
        precondition(events.suffix(2) == ["fade", "hide"])
        print("PASS: overlay geometry, idle timing, fade, reset, and reduced motion")
    }
}

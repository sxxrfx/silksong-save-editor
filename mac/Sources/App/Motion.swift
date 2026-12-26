import AppKit
import QuartzCore

/// Lets the parts of a tile come in one after another, once. Nothing waits for it: names, keys and presses are there from the first frame.
final class Motion: NSObject {
    private var began: CFTimeInterval?, link: CADisplayLink?, known: Set<String> = []
    private weak var view: NSView?
    private static let whole = 1.6

    func begin(_ name: String, in view: NSView) {
        guard known.insert(name).inserted, view.window?.isVisible == true, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        finish()
        (self.view, began) = (view, CACurrentMediaTime())
        link = view.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func tick() {
        guard let began, let view, view.window != nil, CACurrentMediaTime() - began < Motion.whole else { return finish() }
        view.needsDisplay = true
    }

    func finish() {
        link?.invalidate()
        view?.needsDisplay = true
        (link, began, view) = (nil, nil, nil)
    }

    /// From 0 to 1, fast at first. The curve is cubic-bezier(.22, 1, .36, 1).
    func way(_ delay: Double, _ length: Double = 0.9, power: Double = 5) -> CGFloat {
        guard let began else { return 1 }
        return 1 - pow(1 - min(1, max(0, (CACurrentMediaTime() - began - delay) / length)), power)
    }
}

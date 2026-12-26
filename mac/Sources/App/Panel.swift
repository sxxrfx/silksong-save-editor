import AppKit

struct Part {
    enum Look {
        case words(Type, NSColor)
        case button, main, quiet(Type, NSColor)
        case row
        case toggle
        case drawn((NSRect, _ isOver: Bool) -> Void)
    }

    var box: NSRect
    var name: String
    var look: Look
    var spoken: String?
    var isOn: Bool?
    var isEnabled = true
    /// Words that stay out of the way of VoiceOver because a control beside them says the same.
    var isQuiet = false
    /// The tile it lies on, when that has a color of its own.
    var hue: Hue?
    var over: (() -> Void)?
    var run: (() -> Void)?

    static func words(_ text: String, _ box: NSRect, _ type: Type = .plain, _ color: NSColor? = nil) -> Part {
        Part(box: box, name: text, look: .words(type, color ?? theme.text))
    }

    static func button(_ name: String, _ box: NSRect, main: Bool = false, enabled: Bool = true, spoken: String? = nil, _ run: @escaping () -> Void) -> Part {
        Part(box: box, name: name, look: main ? .main : .button, spoken: spoken, isEnabled: enabled, run: run)
    }

    static func quiet(_ name: String, _ box: NSRect, _ type: Type = .plain, _ color: NSColor? = nil, spoken: String? = nil, _ run: @escaping () -> Void) -> Part {
        Part(box: box, name: name, look: .quiet(type, color ?? theme.text), spoken: spoken, run: run)
    }

    var called: String { spoken ?? name }
}

class Panel: NSView {
    var parts: [Part] = [] {
        didSet {
            if let at = focus, !parts.indices.contains(at) || !canFocus(at) { focus = nil }
            needsDisplay = true
        }
    }
    var back: NSColor? { didSet { needsDisplay = true } }
    var radius: CGFloat = 0
    var hasEdge = false
    var isInverse = false
    var isTitleBar = false
    private var over: Int?
    private var down: Int?
    private var focus: Int?
    private var hasKeys = false
    private lazy var spots = Spots(self) { [weak self] i in self.flatMap { $0.parts.indices.contains(i) ? $0.parts[i] : nil } }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { parts.indices.contains(where: canFocus) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func canFocus(_ i: Int) -> Bool { parts[i].run != nil && parts[i].isEnabled }

    func floats(_ back: NSColor, _ radius: CGFloat = 12, edge: Bool = true) {
        (self.back, self.radius, hasEdge) = (back, radius, edge)
        wantsLayer = true
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        needsDisplay = true
    }

    override func draw(_ dirty: NSRect) {
        if let back { fill(bounds, radius, back) }
        if hasEdge { outline(bounds, radius, theme.edge) }
        let text = isInverse ? theme.back : theme.text, edge = isInverse ? theme.third.withAlphaComponent(0.7) : theme.edge
        for (i, part) in parts.enumerated() where part.box.insetBy(dx: -4, dy: -4).intersects(dirty) {
            let isOver = over == i && part.isEnabled && part.run != nil, box = part.box
            let hover = part.hue?.text.withAlphaComponent(0.12) ?? (isInverse ? theme.back.withAlphaComponent(0.12) : theme.selected)
            switch part.look {
            case .words(let type, let color): type.draw(part.name, in: box, color)
            case .button:
                let round = isInverse ? 6 : min(16, box.height / 2)
                if part.isOn == true { fill(box, round, isInverse ? theme.back : theme.selected) } else if isOver { fill(box, round, hover) }
                outline(box, round, part.hue?.text.withAlphaComponent(0.5) ?? (part.isEnabled ? edge : theme.line))
                let color = part.hue?.text ?? (!part.isEnabled ? theme.third : part.isOn == true && isInverse ? theme.text : text)
                Type.centre.draw(part.name, in: box.insetBy(dx: 6, dy: 0), color)
            case .main:
                let round = min(16, box.height / 2), main = part.hue?.text ?? theme.main, ink = part.hue?.back ?? theme.onMain
                if part.isEnabled { fill(box, round, isOver ? main.blended(withFraction: 0.12, of: ink)! : main) } else { outline(box, round, theme.line) }
                Type(weight: part.isEnabled ? .semibold : .regular, align: .center).draw(part.name, in: box.insetBy(dx: 6, dy: 0), part.isEnabled ? ink : theme.third)
            case .quiet(let type, let color):
                if isOver || part.isOn == true { fill(box, 6, hover) }
                type.draw(part.name, in: box.insetBy(dx: 6, dy: 0), part.isEnabled ? color : theme.third)
            case .row: if isOver || part.isOn == true { fill(box, 6, hover) }
            case .toggle:
                let on = part.isOn == true
                if on { fill(box, box.height / 2, theme.main) } else { outline(box, box.height / 2, theme.edge) }
                let size = box.height - 8
                fill(NSRect(x: on ? box.maxX - size - 4 : box.minX + 4, y: box.minY + 4, width: size, height: size), size / 2, on ? theme.onMain : theme.third)
            case .drawn(let draw): draw(box, isOver)
            }
            if focus == i, hasKeys, window?.firstResponder == self { outline(box.insetBy(dx: -3, dy: -3), min(box.height > 120 ? 23 : 19, box.height / 2 + 3), part.hue?.text ?? text, 2) }
        }
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    func part(at point: NSPoint) -> Int? { parts.lastIndex { $0.run != nil && $0.box.contains(point) } }
    func place(_ event: NSEvent) -> NSPoint { convert(event.locationInWindow, from: nil) }

    var left: (() -> Void)?

    private func move(over new: Int?) {
        guard new != over else { return }
        over = new
        needsDisplay = true
        if let new { parts[new].over?() } else { left?() }
    }

    override func mouseMoved(with event: NSEvent) { move(over: part(at: place(event))) }
    override func mouseExited(with event: NSEvent) { move(over: nil) }

    /// Up in the title bar macOS would take every press for itself and move the window.
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        down = part(at: place(event))
        focus = nil
        guard down == nil else { return }
        guard isTitleBar else { return super.mouseDown(with: event) }
        guard event.clickCount == 2 else { return window?.performDrag(with: event) ?? () }
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "None": break
        case "Minimize": window?.performMiniaturize(nil)
        default: window?.performZoom(nil)
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { down = nil }
        if let i = down, parts.indices.contains(i), part(at: place(event)) == i, parts[i].isEnabled { parts[i].run?() }
    }

    override func becomeFirstResponder() -> Bool {
        if focus == nil { focus = parts.indices.first(where: canFocus) }
        hasKeys = NSApp.currentEvent?.type == .keyDown
        needsDisplay = true
        return true
    }

    override func resignFirstResponder() -> Bool {
        needsDisplay = true
        if hasKeys { left?() }
        return true
    }

    var focused: Part? { focus.map { parts[$0] } }

    func focus(on name: String) {
        focus = parts.indices.first { canFocus($0) && parts[$0].called == name }
        window?.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        let places = parts.indices.filter(canFocus), at = focus.flatMap { places.firstIndex(of: $0) }
        // The first arrow only shows where the keyboard is.
        if !hasKeys, [123, 124, 125, 126].contains(event.keyCode) { hasKeys = true; needsDisplay = true; return }
        hasKeys = true
        switch event.keyCode {
        case 48:
            let isBack = event.modifierFlags.contains(.shift), next = (at ?? (isBack ? places.count : -1)) + (isBack ? -1 : 1)
            if places.indices.contains(next) { focus = places[next] } else if isBack { window?.selectPreviousKeyView(self) } else { window?.selectNextKeyView(self) }
        case 125, 124: if let at { focus = places[min(places.count - 1, at + 1)] }
        case 126, 123: if let at { focus = places[max(0, at - 1)] }
        case 36, 49, 76: if let focus { parts[focus].run?() }
        default: return super.keyDown(with: event)
        }
        // What the pointer shows, the keyboard shows too.
        if let focus, focus != at.map({ places[$0] }) { if let over = parts[focus].over { over() } else { left?() } }
        needsDisplay = true
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        parts.indices.filter { !parts[$0].isQuiet && !parts[$0].called.isEmpty }.map(spots.at) + NSAccessibility.unignoredChildren(from: subviews.filter { !$0.isHidden })
    }

    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        guard let window else { return self }
        let place = convert(window.convertPoint(fromScreen: point), from: nil)
        if let view = subviews.last(where: { !$0.isHidden && $0.frame.contains(place) }) { return view.accessibilityHitTest(point) }
        return accessibilityChildren()?.compactMap { $0 as? Spot }.last { $0.part()?.box.contains(place) == true } ?? self
    }
}

/// VoiceOver is another program. It asks about an element long after it got the list of them, and macOS doesn't keep them.
/// So each one stays as long as its view, and looks up what is in its place now.
final class Spots {
    private unowned let view: NSView
    private let part: (Int) -> Part?
    private var all: [Spot] = []

    init(_ view: NSView, _ part: @escaping (Int) -> Part?) {
        self.view = view
        self.part = part
    }

    func at(_ i: Int) -> Spot {
        while all.count <= i { all.append(Spot(view) { [part, n = all.count] in part(n) }) }
        return all[i]
    }
}

final class Spot: NSAccessibilityElement {
    let part: () -> Part?

    init(_ view: NSView, _ part: @escaping () -> Part?) {
        self.part = part
        super.init()
        setAccessibilityParent(view)
    }

    override func accessibilityLabel() -> String? { part()?.called }
    override func isAccessibilityEnabled() -> Bool { part()?.isEnabled ?? false }
    override func accessibilityRole() -> NSAccessibility.Role? {
        guard let part = part(), part.run != nil else { return .staticText }
        return part.isOn == nil ? .button : .checkBox
    }
    override func accessibilityValue() -> Any? {
        guard let part = part() else { return nil }
        return part.isOn.map { $0 ? 1 : 0 } ?? (part.run == nil ? part.called : nil)
    }

    override func accessibilityFrame() -> NSRect {
        guard let part = part(), let view = accessibilityParent() as? NSView, let window = view.window else { return .zero }
        return window.convertToScreen(view.convert(part.box, to: nil))
    }

    override func accessibilityPerformPress() -> Bool {
        guard let part = part(), part.isEnabled, let run = part.run else { return false }
        run()
        return true
    }
}

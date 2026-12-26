import AppKit
import Core
import Editor
import Files

final class Thumbs {
    private let session: Session, places: Layout
    private var known: [String: NSImage] = [:]

    init(_ session: Session, _ places: Layout) {
        self.session = session
        self.places = places
    }

    func forget() { known = [:] }

    func draw(_ sheet: Sheet?, _ old: Sheet? = nil, _ size: NSSize = NSSize(width: 104, height: 52)) -> NSImage {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let whole = NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh)
        fill(whole, 6, theme.isDark ? theme.tile : theme.text)
        if let sheet {
            let across = (whole.width - 8) / places.width, down = (whole.height - 8) / places.height, book = session.book
            let has = NSColor(white: theme.isDark ? 0.68 : 0.8, alpha: 1)
            for i in book.things.indices {
                let isNew = old.map { $0[i] != sheet[i] } ?? false
                guard isNew || book.has(i, sheet) else { continue }
                (isNew ? Theme.dark.main : has).setFill()
                NSRect(x: 4 + places.tiles[i].x * across, y: whole.height - 4 - (places.tiles[i].y + places.pitch) * down,
                       width: places.pitch * across * 0.76, height: places.pitch * down * 0.76).fill()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }

    func image(_ index: Int, makes: Bool) -> NSImage? {
        let version = session.versions[index], before = index > 0 && version.kind == .edited ? session.versions[index - 1] : nil
        let key = version.print + (before?.print ?? "")
        if let image = known[key] { return image }
        guard makes else { return nil }
        if known.count > 60 { known = [:] }
        let image = draw(session.sheet(version), before.flatMap(session.sheet))
        known[key] = image
        return image
    }
}

final class Strip: NSView {
    private let session: Session, thumbs: Thumbs
    private var offset: CGFloat = 0
    private var over: Int?
    private var titles: [String: String] = [:]
    private var isMaking = false, hasKeys = false
    static let wide: CGFloat = 112, step: CGFloat = 118

    var looks: (Int?) -> Void = { _ in }
    var names: () -> Void = {}

    init(_ session: Session, _ thumbs: Thumbs) {
        self.session = session
        self.thumbs = thumbs
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    var count: Int { session.versions.count + (session.hasChanges ? 1 : 0) }
    private var most: CGFloat { max(0, CGFloat(count) * Strip.step + 40 - bounds.width) }

    func box(_ i: Int) -> NSRect { NSRect(x: 20 + CGFloat(i) * Strip.step - offset, y: 8, width: Strip.wide, height: 110) }

    func update() {
        let at = CGFloat(session.position) * Strip.step
        if at < offset + 100 { offset = at - 100 } else if at + Strip.wide + 120 > offset + bounds.width { offset = at + Strip.wide + 120 - bounds.width }
        offset = min(max(0, offset), most)
        needsDisplay = true
    }

    func title(_ i: Int) -> String {
        guard i < session.versions.count else { return "Not saved yet" }
        let version = session.versions[i], key = version.print + "\(version.time)" + version.name
        if let known = titles[key] { return known }
        let title = session.title(version)
        titles[key] = title
        return title
    }

    func words(_ i: Int) -> String {
        guard i < session.versions.count else { return "Now, not saved yet" }
        let version = session.versions[i], title = title(i)
        return "\(Moment(version.time).words), \(title.isEmpty ? version.about : title)"
    }

    override func draw(_ dirty: NSRect) {
        theme.line.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        guard session.place == .open else { return }
        var isShort = false
        for i in 0..<count {
            let box = box(i)
            guard box.maxX > 0, box.minX < bounds.width else { continue }
            let isChosen = i == session.position, isSaved = i < session.versions.count
            if isChosen { fill(box, 7, theme.selected) } else if over == i { fill(box, 7, theme.panel) }
            if isChosen, session.seen != nil { outline(box.insetBy(dx: -2, dy: -2), 9, theme.past, 2) }
            let version = isSaved ? session.versions[i] : nil
            var when = "Now"
            if let version {
                let moment = Moment(version.time)
                when = i > 0 && Moment(session.versions[i - 1].time).day == moment.day ? moment.clock : moment.day
            }
            let small = Type(size: 12), inside = box.insetBy(dx: 4, dy: 4)
            small.draw(when, in: NSRect(x: inside.minX, y: inside.minY, width: inside.width, height: 16), isChosen ? theme.text : theme.second)
            let place = NSRect(x: inside.minX, y: inside.minY + 20, width: 104, height: 52)
            if let image = isSaved ? thumbs.image(i, makes: false) : session.draft.map({ thumbs.draw($0.sheet, $0.was) }) {
                image.draw(in: place, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            } else {
                fill(place, 3, theme.tile)
                isShort = true
            }
            let isMine = version == nil || version?.kind == .edited
            small.draw(title(i), in: NSRect(x: inside.minX, y: inside.minY + 76, width: inside.width, height: 16),
                       version?.name.isEmpty == false ? theme.text : isMine ? theme.main : theme.third)
        }
        if hasKeys, window?.firstResponder == self { outline(bounds.insetBy(dx: 3, dy: 3), 6, theme.text, 2) }
        if isShort { makeOne() }
    }

    /// Drawing one takes a few milliseconds, so they come one after another and the window never waits.
    private func makeOne() {
        guard !isMaking else { return }
        isMaking = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isMaking = false
            guard session.place == .open else { return }
            if let next = missing {
                _ = thumbs.image(next, makes: true)
                needsDisplay = true
                makeOne()
            }
        }
    }

    private var missing: Int? {
        session.versions.indices.reversed().first { box($0).maxX > 0 && box($0).minX < bounds.width && thumbs.image($0, makes: false) == nil }
    }

    func finish() {
        while session.place == .open, let next = missing { _ = thumbs.image(next, makes: true) }
        needsDisplay = true
    }

    private func index(_ event: NSEvent) -> Int { Int(floor((convert(event.locationInWindow, from: nil).x + offset - 17) / Strip.step)) }

    private func look(_ event: NSEvent) {
        guard session.place == .open, count > 0 else { return }
        let i = min(max(0, index(event)), count - 1)
        looks(i >= session.versions.count ? nil : i)
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseMoved(with event: NSEvent) { point(at: index(event)) }
    override func mouseExited(with event: NSEvent) { point(at: nil) }
    private func point(at i: Int?) { if over != i { over = i; needsDisplay = true } }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { return names() }
        look(event)
    }

    override func mouseDragged(with event: NSEvent) { look(event) }

    override func scrollWheel(with event: NSEvent) {
        let by = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        offset = min(max(0, offset - by), most)
        needsDisplay = true
    }

    override var acceptsFirstResponder: Bool { session.place == .open }
    override func becomeFirstResponder() -> Bool {
        hasKeys = NSApp.currentEvent?.type == .keyDown
        needsDisplay = true
        return true
    }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }

    override func keyDown(with event: NSEvent) {
        hasKeys = true
        switch event.keyCode {
        case 123: session.step(-1)
        case 124: session.step(1)
        case 36, 76: if session.seen != nil { session.goBack() }
        case 48: if event.modifierFlags.contains(.shift) { window?.selectPreviousKeyView(self) } else { window?.selectNextKeyView(self) }
        default: super.keyDown(with: event)
        }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .list }
    override func accessibilityLabel() -> String? { "Versions" }
    override func accessibilityChildren() -> [Any]? {
        guard session.place == .open else { return [] }
        return (0..<count).map(spots.at)
    }

    private lazy var spots = Spots(self) { [weak self] i in
        guard let me = self, me.session.place == .open, i < me.count else { return nil }
        return Part(box: me.box(i), name: me.words(i), look: .row, isOn: i == me.session.position, run: { me.looks(i >= me.session.versions.count ? nil : i) })
    }
}

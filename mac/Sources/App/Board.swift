import AppKit
import Core
import Editor
import IOSurface

final class Board: NSView {
    private let book: Book
    private(set) var layout: Layout
    private var room = (width: 0.0, height: 0.0, larger: false)
    private var tiles: [CALayer] = []
    private var shown: [Tile] = []
    private var pictures: [Int?] = []
    private var dimmed: Set<Int>?
    private var badges: [Int: CALayer] = [:], rings: [Int: CALayer] = [:], lines: [Int: CALayer] = [:]
    private var words: [String: CGImage] = [:]
    /// `haze` dims the tiles Hornet doesn't have, and `veil` everything that isn't meant right now.
    /// One layer over hundreds of tiles costs much less than making each of them see-through.
    private let faint = CALayer(), haze = CALayer(), ground = CALayer(), veil = CALayer(), top = CALayer(), cursor = CALayer()

    private(set) var place: Int
    var pressed: (Int) -> Void = { _ in }
    var pointed: (Int?) -> Void = { _ in }
    var sweeps: (Int) -> Bool? = { _ in nil }
    var sweep: (Int, _ gives: Bool) -> Void = { _, _ in }
    var says: (Int) -> String = { _ in "" }

    init(_ book: Book) {
        self.book = book
        layout = Layout(book, width: 1140, height: 580)
        place = book["count:geo"] ?? 0
        super.init(frame: .zero)
        wantsLayer = true
        for part in [faint, haze, ground, veil, top, cursor] {
            part.actions = Board.still
            layer!.addSublayer(part)
        }
        tiles = book.things.map { _ in
            let tile = CALayer()
            tile.cornerRadius = 5
            tile.actions = Board.still
            faint.addSublayer(tile)
            return tile
        }
        shown = tiles.map { _ in Tile() }
        pictures = tiles.map { _ in nil }
        cursor.borderWidth = 2
        cursor.isHidden = true
        veil.isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    /// Nothing on the board moves or fades by itself.
    static let still: [String: CAAction] = ["position", "bounds", "contents", "contentsRect", "backgroundColor", "borderColor", "borderWidth", "opacity",
                                            "hidden", "sublayers", "cornerRadius"].reduce(into: [:]) { $0[$1] = NSNull() }

    var size: CGFloat { layout.pitch - 2 }

    func box(_ i: Int) -> NSRect { NSRect(x: layout.tiles[i].x, y: layout.tiles[i].y, width: size, height: size) }

    func lay(_ width: Double, _ height: Double, larger: Bool) {
        guard room.width != width || room.height != height || room.larger != larger else { return }
        room = (width, height, larger)
        let layout = Layout(book, width: width, height: height, larger: larger)
        guard layout != self.layout || frame.isEmpty else { return }
        self.layout = layout
        setFrameSize(NSSize(width: layout.width + 6, height: layout.height + 4))
        for i in tiles.indices {
            tiles[i].frame = box(i)
            dress(i)
        }
        moveCursor()
    }

    func show(_ new: [Tile], _ newPictures: [Int?], _ sheet: IOSurface?, dimmed newDimmed: Set<Int>?, all: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if all { words = [:] }
        for i in tiles.indices {
            let isDim = newDimmed?.contains(i) ?? false, wasDim = dimmed?.contains(i) ?? false
            if all || pictures[i] != newPictures[i] {
                tiles[i].contents = newPictures[i] == nil ? nil : sheet
                tiles[i].contentsRect = newPictures[i].map(Pictures.place) ?? .zero
                pictures[i] = newPictures[i]
            }
            guard all || shown[i] != new[i] || isDim != wasDim || (dimmed == nil) != (newDimmed == nil) else { continue }
            shown[i] = new[i]
            let tile = tiles[i], isLit = new[i].isLit
            tile.backgroundColor = theme.tile.cgColor
            tile.borderColor = theme.edge.cgColor
            tile.borderWidth = isLit ? 0 : 1
            let isMeant = newDimmed != nil && !isDim, home = isMeant ? top : isLit ? ground : faint
            if tile.superlayer !== home { home.addSublayer(tile) }
            tile.opacity = isMeant && !isLit ? theme.missing : 1
            dress(i, on: isMeant ? top : ground)
        }
        dimmed = newDimmed
        veil.isHidden = newDimmed == nil
        for part in [haze, veil] { part.frame = bounds.insetBy(dx: -4, dy: -4) }
        haze.backgroundColor = theme.back.withAlphaComponent(1 - CGFloat(theme.missing)).cgColor
        veil.backgroundColor = theme.back.withAlphaComponent(0.86).cgColor
        cursor.borderColor = theme.text.cgColor
        CATransaction.commit()
    }

    /// A number never lies over the tile before it, whose own number would then read as another one.
    private func dress(_ i: Int, on home: CALayer? = nil) {
        let tile = shown[i], box = box(i)
        func layer(_ all: inout [Int: CALayer], _ isThere: Bool) -> CALayer? {
            guard isThere else { all.removeValue(forKey: i)?.removeFromSuperlayer(); return nil }
            let part = all[i] ?? CALayer()
            if all[i] == nil { part.actions = Board.still }
            all[i] = part
            (home ?? part.superlayer ?? ground).addSublayer(part)
            return part
        }
        if let ring = layer(&rings, tile.ring != .none) {
            let isThin = tile.ring == .thin
            ring.frame = box.insetBy(dx: isThin ? -1 : -2, dy: isThin ? -1 : -2)
            ring.cornerRadius = isThin ? 6 : 7
            ring.borderWidth = isThin ? 1 : 2
            ring.borderColor = (tile.ring == .change ? theme.main : theme.past).cgColor
            ring.opacity = isThin ? 0.6 : 1
        }
        if let line = layer(&lines, tile.isWorn) {
            line.frame = NSRect(x: box.minX + 7, y: box.maxY - 4, width: box.width - 14, height: 2)
            line.backgroundColor = NSColor.white.cgColor
        }
        if let badge = layer(&badges, !tile.badge.isEmpty), var image = image(tile.badge) {
            let room = box.width + 1
            if CGFloat(image.width) / 2 > room * 1.4, let number = Int(tile.badge), number >= 1000 { image = self.image("\(number / 1000)k") ?? image }
            let scale = min(1, room * 2 / CGFloat(image.width)) / 2
            let size = NSSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            badge.frame = NSRect(x: box.maxX - size.width - 1, y: box.maxY - size.height - 1, width: size.width, height: size.height)
            badge.contents = image
        }
    }

    private func image(_ text: String) -> CGImage? {
        if let known = words[text] { return known }
        let type = Type(size: 9, weight: .bold, align: .center), width = type.measure(text).width + 5
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width) * 2, pixelsHigh: 22, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: width, height: 11)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        fill(NSRect(x: 0, y: 0, width: width, height: 11), 3, NSColor.black.withAlphaComponent(0.8))
        type.draw(text, in: NSRect(x: 0, y: 0, width: width, height: 11), .white)
        NSGraphicsContext.restoreGraphicsState()
        words[text] = rep.cgImage
        return rep.cgImage
    }

    private var first: Int?, gives: Bool?

    func tile(at point: NSPoint) -> Int? { layout.tiles.indices.first { box($0).insetBy(dx: -1, dy: -1).contains(point) } }
    private func tile(_ event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        return visibleRect.contains(point) ? tile(at: point) : nil
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseMoved(with event: NSEvent) { pointed(tile(event)) }
    override func mouseExited(with event: NSEvent) { pointed(nil) }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        cursor.isHidden = true
        first = tile(event)
        gives = first.flatMap(sweeps)
        if first == nil { super.mouseDown(with: event) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let gives, let i = tile(event), i != first else { return }
        if let first { sweep(first, gives) }
        first = nil
        sweep(i, gives)
        pointed(i)
    }

    override func mouseUp(with event: NSEvent) {
        if let i = first, tile(event) == i { move(to: i, shows: false); pressed(i) }
        first = nil
        gives = nil
    }

    override var acceptsFirstResponder: Bool { !isHiddenOrHasHiddenAncestor }

    override func becomeFirstResponder() -> Bool {
        cursor.isHidden = NSApp.currentEvent?.type != .keyDown
        return true
    }

    override func resignFirstResponder() -> Bool {
        cursor.isHidden = true
        return true
    }

    func move(to i: Int, shows: Bool = true) {
        place = i
        cursor.isHidden = !shows
        moveCursor()
        scrollToVisible(box(i).insetBy(dx: -20, dy: -30))
    }

    private func moveCursor() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cursor.frame = box(place).insetBy(dx: -4, dy: -4)
        cursor.cornerRadius = 9
        CATransaction.commit()
    }

    override func keyDown(with event: NSEvent) {
        let ways: [UInt16: (Double, Double)] = [123: (-1, 0), 124: (1, 0), 125: (0, 1), 126: (0, -1)]
        if let (dx, dy) = ways[event.keyCode] {
            if let next = layout.next(from: place, dx, dy) { move(to: next); pointed(next) }
        } else if [36, 49, 76].contains(event.keyCode) {
            cursor.isHidden = false
            pressed(place)
        } else if event.keyCode == 48 {
            if event.modifierFlags.contains(.shift) { window?.selectPreviousKeyView(self) } else { window?.selectNextKeyView(self) }
        } else { super.keyDown(with: event) }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Everything in this save" }
    override func accessibilityChildren() -> [Any]? {
        NSAccessibility.unignoredChildren(from: subviews) + tiles.indices.map(spots.at)
    }

    private lazy var spots = Spots(self) { [weak self] i in self.map { me in Part(box: me.box(i), name: me.says(i), look: .row, run: { me.pressed(i) }) } }

    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        guard let window else { return self }
        let place = convert(window.convertPoint(fromScreen: point), from: nil)
        if let head = subviews.first(where: { $0.frame.contains(place) }) { return head.accessibilityHitTest(point) }
        return tile(at: place).map(spots.at) ?? self
    }
}

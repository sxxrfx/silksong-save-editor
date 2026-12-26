import AppKit
import Core
import Editor
import Files

/// The colors of a tile, the same in light and dark.
struct Hue {
    let back, text, accent: NSColor

    static let lilac = Hue(back: hex(0xD5C4FF), text: hex(0x1C1036), accent: hex(0x3B1A9E))
    static let cream = Hue(back: hex(0xFFF3E2), text: hex(0x191412), accent: hex(0xDC4A0B))
    static let mint = Hue(back: hex(0xBDF5D6), text: hex(0x06281D), accent: hex(0x0A7A52))
}

extension Type {
    /// As large as the box allows, without breaking a word.
    func fitting(_ text: String, _ box: NSSize, most: CGFloat, least: CGFloat = 15) -> Type {
        var type = self
        type.size = most
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        while type.size > least, type.measure(text, width: box.width).height > box.height || words.contains(where: { type.measure($0).width > box.width }) { type.size -= 2 }
        return type
    }
}

/// Parts of a screen in full color. Each one comes in a little later than the one before it.
struct Tiles {
    private(set) var parts: [Part] = []
    let motion: Motion
    private var delay = 0.0

    init(_ motion: Motion) { self.motion = motion }

    mutating func add(_ part: Part) { parts.append(part) }

    /// Without a color it is a calm panel, like everything else in the window.
    mutating func tile(_ box: NSRect, _ hue: Hue?) {
        add(Part(box: box, name: "", look: .drawn { box, _ in fill(box, 20, hue?.back ?? theme.panel) }))
    }

    /// Fills its box, and ends where the digits end. The words beside it say it to VoiceOver.
    mutating func number(_ text: String, _ box: NSRect, _ color: NSColor) {
        var type = Type.number
        type.size = 100
        type.size = max(24, floor(100 * min(box.width / (type.measure(text).width + 3.5 * CGFloat(text.filter(\.isLetter).count)), box.height / type.font.capHeight)))
        let place = NSRect(x: box.minX - type.size * 0.045, y: box.minY + type.font.capHeight, width: box.width * 1.2, height: 0)
        let digits = text.prefix { $0.isNumber || $0 == "," }, whole = Double(digits.filter(\.isNumber)) ?? 0, start = delay
        delay += 0.06
        add(Part(box: box, name: "", look: .drawn { [motion] _, _ in
            let way = motion.way(start, 0.95, power: 4), shown = way < 1 && !digits.isEmpty ? grouped(Int(whole * way)) + text.dropFirst(digits.count) : text
            let words = NSMutableAttributedString(string: shown, attributes: type.attributes(color))
            // Letters need more room than digits, or f and t run into each other.
            if let letter = shown.firstIndex(where: \.isLetter) { words.addAttribute(.kern, value: type.size * -0.015, range: NSRange(letter..., in: shown)) }
            words.draw(with: place, options: [])
        }))
    }

    mutating func words(_ text: String, _ box: NSRect, _ type: Type, _ color: NSColor, spoken: String? = nil) {
        guard !text.isEmpty else { return }
        let start = delay
        delay += 0.06
        add(Part(box: box, name: "", look: .drawn { [motion] box, _ in
            let way = motion.way(start), size = NSSize(width: box.width, height: box.height + 3)
            guard way < 1 else { return type.draw(text, in: NSRect(origin: box.origin, size: size), color) }
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: box.insetBy(dx: -2, dy: -type.size * 0.12)).addClip()
            type.draw(text, in: NSRect(origin: NSPoint(x: box.minX, y: box.minY + (1 - way) * (box.height + type.size * 0.2)), size: size), color)
            NSGraphicsContext.restoreGraphicsState()
        }, spoken: spoken ?? text))
    }

    typealias Button = (name: String, run: () -> Void)

    static func width(_ buttons: [Button]) -> CGFloat { buttons.reduce(-8) { $0 + Type.strong.measure($1.name).width + 38 } }

    mutating func buttons(_ all: [Button], x: CGFloat, bottom: CGFloat, _ hue: Hue?, main: Bool = true) {
        var x = x
        for (i, button) in all.enumerated() {
            let wide = Type.strong.measure(button.name).width + 30
            var part = Part.button(button.name, NSRect(x: x, y: bottom - 32, width: wide, height: 32), main: main && i == 0, button.run)
            part.hue = hue
            add(part)
            x += wide + 8
        }
    }

    /// The number, then what it counts, then a note and a button at the bottom right.
    mutating func fact(_ number: String, _ say: String, _ box: NSRect, _ hue: Hue, pad: CGFloat, most: CGFloat, note: String = "", button: Button? = nil, main: Bool = false, isQuiet: Bool = false) {
        tile(box, hue)
        var inside = box.insetBy(dx: pad, dy: pad), low = inside
        let buttons = button.map { [$0] } ?? [], small = Type(size: 14, lines: 0)
        if !buttons.isEmpty { low.size.width -= Tiles.width(buttons) + 14 }
        let below = note.isEmpty ? 0 : small.measure(note, width: low.width).height
        let type = Type.sentence.fitting(say, NSSize(width: low.width, height: min(62, inside.height * 0.42)), most: most), high = type.measure(say, width: low.width).height
        inside.size.height -= below + high + pad * 0.6
        self.number(number, inside, hue.text)
        words(say, NSRect(x: low.minX, y: low.maxY - below - high, width: low.width, height: high), type, hue.text, spoken: isQuiet ? "" : "\(number) \(say)")
        words(note, NSRect(x: low.minX, y: low.maxY - below, width: low.width, height: below), small, hue.text, spoken: isQuiet ? "" : note)
        self.buttons(buttons, x: low.maxX + 14, bottom: low.maxY, hue, main: main)
    }
}

extension Screen {
    /// The part of the window for tiles, and the space inside each of them.
    private func room(_ whole: NSRect) -> (NSRect, pad: CGFloat) {
        let size = NSSize(width: min(1480, whole.width - 40), height: min(860, whole.height))
        let room = NSRect(x: (whole.midX - size.width / 2).rounded(), y: (whole.midY - size.height / 2).rounded(), width: size.width, height: size.height)
        return (room, max(20, min(34, (room.height / 18).rounded())))
    }

    /// Divides a box into two, with the usual space between them.
    private func split(_ box: NSRect, _ part: CGFloat, across: Bool) -> (NSRect, NSRect) {
        let edge: CGRectEdge = across ? .minXEdge : .minYEdge, (first, rest) = box.divided(atDistance: (((across ? box.width : box.height) - 14) * part).rounded(), from: edge)
        return (first, rest.divided(atDistance: 14, from: edge).remainder)
    }

    func overview() -> Content {
        let facts = session.overview!, whole = NSRect(x: 0, y: Screen.barHeight, width: root.bounds.width, height: root.bounds.height - Screen.barHeight - Screen.stripHeight)
        let (room, pad) = room(NSRect(x: 0, y: 6, width: whole.width, height: whole.height - 18))
        let (top, low) = split(room, 0.56, across: false), (far, time) = split(top, 0.62, across: true), (gone, near) = split(low, 0.62, across: true)
        var tiles = Tiles(motion)
        let show = { [weak self] (i: Int) -> Void in self?.toggle(.section(i)) }

        let changes = session.changes.count, note = session.seenVersion.map { "This is the version from \(Moment($0.time).inside)." }
            ?? (changes == 0 ? "" : "With your \(count(changes, "change")), not saved yet.")
        tiles.fact("\(facts.complete)%", "of the game is complete", far, .lilac, pad: pad, most: 28, note: note, button: ("Back to the board", { [weak self] in self?.toggle(.overview) }), main: true)
        tiles.fact(facts.time.big, facts.time.words, time, .cream, pad: pad, most: 22)
        if let i = facts.nearest {
            let name = facts.parts[i].name
            tiles.fact("\(facts.parts[i].missing) left", "until \(name) \(name.hasSuffix("s") ? "are" : "is") complete", near, .mint, pad: pad, most: 22, button: ("Show them", { show(i) }))
        } else { tiles.fact("All \(facts.all)", "things are here", near, .mint, pad: pad, most: 22) }

        tiles.tile(gone, nil)
        let inside = gone.insetBy(dx: pad, dy: pad)
        let pointed = hoveredGroup.flatMap { facts.parts.indices.contains($0) ? $0 : nil }, head = pointed.map { facts.parts[$0].words } ?? facts.whatIsMissing
        tiles.words(head, NSRect(x: inside.minX, y: inside.minY - 4, width: inside.width, height: 30), Type(size: 22, weight: .semibold, spacing: -0.026), theme.text)
        let most = facts.most.map { facts.parts[$0].missing } ?? 1, step = (inside.width + 10) / CGFloat(facts.parts.count), chart = NSRect(x: inside.minX, y: inside.minY + 34, width: inside.width, height: inside.height - 34)
        for (i, part) in facts.parts.enumerated() {
            let box = NSRect(x: chart.minX + CGFloat(i) * step, y: chart.minY, width: step - 10, height: chart.height), start = 0.2 + 0.05 * Double(i)
            let isMain = i == (pointed ?? facts.most), color = isMain ? theme.main : theme.main.withAlphaComponent(pointed == nil ? 0.42 : 0.22)
            tiles.add(Part(box: box, name: "", look: .drawn { [motion] box, _ in
                let full = max(5, (box.height - 40) * CGFloat(part.missing) / CGFloat(most)), high = max(1, full * motion.way(start)), bottom = box.maxY - 20
                fill(NSRect(x: box.minX, y: bottom - high, width: box.width, height: high), min(7, high / 2), color)
                Type(weight: isMain ? .semibold : .regular, align: .center).draw("\(part.missing)", in: NSRect(x: box.minX - 5, y: bottom - high - 19, width: box.width + 10, height: 17), isMain ? theme.text : theme.second)
                Type.centre.draw(part.name, in: NSRect(x: box.minX - 5, y: bottom + 4, width: box.width + 10, height: 17), isMain ? theme.text : theme.second)
            }, spoken: part.words, over: { [weak self] in self?.hover(i) }, run: { show(i) }))
        }
        return (tiles.parts, whole, .plain)
    }

    /// Instead of the board, while there is nothing to show on it.
    func full() -> Content {
        let whole = root.bounds, (room, pad) = room(NSRect(x: 0, y: Screen.barHeight, width: whole.width, height: whole.height - Screen.barHeight - 20)), n = session.number
        var tiles = Tiles(motion)
        func say(_ title: String, _ words: String, _ buttons: [Tiles.Button], _ box: NSRect, _ hue: Hue?) {
            tiles.tile(box, hue)
            let inside = box.insetBy(dx: pad, dy: pad), small = Type(size: 15, lines: 0), wide = min(560, inside.width)
            let high = small.measure(words, width: wide).height, low = inside.maxY - (buttons.isEmpty ? 0 : 52) - high
            let room = NSRect(x: inside.minX, y: inside.minY, width: inside.width, height: low - 20 - inside.minY)
            tiles.words(title, room, .sentence.fitting(title, room.size, most: 112), hue?.text ?? theme.text, spoken: title.replacingOccurrences(of: "\u{a0}", with: " "))
            tiles.words(words, NSRect(x: inside.minX, y: low, width: wide, height: high), small, hue?.text ?? theme.second)
            tiles.buttons(buttons, x: inside.minX, bottom: inside.maxY, hue)
        }
        let others: Tiles.Button = ("Open another slot", { [weak self] in self?.session.choose() }), file: Tiles.Button = ("Open a file", { [weak self] in self?.chooseFile() })
        switch session.place {
        case .choosing:
            let (ask, slots) = split(room, 0.42, across: true)
            say("Which save is\u{a0}it?", "Every version is kept from now on, starting with the copies Silksong kept itself. You can always go back to one.", [], ask, .lilac)
            choice(session.slots(), slots, pad, &tiles)
        case .noSaves:
            say("No Silksong saves on this Mac", "The game makes one the first time you rest at a bench. If yours are somewhere else, choose the folder.",
                [("Choose a folder", { [weak self] in self?.chooseFolder() }), ("Look again", { [weak self] in self?.session.start() })], room, .lilac)
        case .empty:
            var buttons: [Tiles.Button] = []
            if let last = session.lastGood { buttons.append(("Go back to \(Moment(last.time).inside)", { [weak self] in self?.goBack(to: last) })) }
            if let from = session.slots().first(where: { $0.sheet != nil })?.number { buttons.append(("Copy slot \(from) here", { [weak self] in self?.session.open(from); self?.session.copy(to: n) })) }
            say("Slot \(n) is empty", "A new save has to start in the game. You can also copy one here from another slot, or from a file.", buttons + [file, others], room, .lilac)
        case .damaged:
            // The damage is told calmly. The color is for the way out.
            let good = session.lastGood.flatMap { version in session.sheet(version).map { (version, $0) } }, (left, right) = split(room, 0.56, across: true)
            say("Slot \(n) can’t be read", "The reason: \(session.why). " + (good == nil ? "There is no other version of it here." : "The damaged file is kept too."), [file, others], good == nil ? room : left, nil)
            guard let (version, sheet) = good else { break }
            var above = right
            above.size.height -= 48
            let words = "complete in the last good version, from \(Moment(version.time).inside)"
            tiles.tile(right, .lilac)
            tiles.fact("\(sheet.completion)%", words, above, .lilac, pad: pad, most: 28)
            tiles.buttons([("Go back to the good one", { [weak self] in self?.goBack(to: version) })], x: right.minX + pad, bottom: right.maxY - pad, .lilac)
        case .open: break
        }
        return (tiles.parts, whole, .plain)
    }

    /// The save played last has the large tile, and the others have a row each.
    private func choice(_ slots: [Session.SlotInfo], _ box: NSRect, _ pad: CGFloat, _ tiles: inout Tiles) {
        let last = slots.filter { $0.sheet != nil }.max { $0.time < $1.time }, (large, list) = last == nil ? (.zero, box) : split(box, 0.56, across: false)
        tiles.tile(list, nil)
        let edge = pad * 0.5, high = (list.height - 2 * edge) / CGFloat(last == nil ? 4 : 3)
        var y = list.minY + edge
        for info in slots {
            let facts = info.sheet.map { Overview($0, book) }, when = info.isEmpty ? "" : Moment(info.time).words, percent = facts.map { "\($0.complete)% complete" } ?? (info.isEmpty ? "Empty" : "Can’t be read")
            let spoken = ["Slot \(info.number)", percent, when].filter { !$0.isEmpty }.joined(separator: ", "), go = { [weak self] () -> Void in self?.go(to: info.number) }
            if info.number == last?.number, let facts {
                tiles.fact("\(facts.complete)%", "Slot \(info.number), \(facts.time.big) \(facts.time.words)", large, .cream, pad: pad, most: 26, note: "The latest, from \(Moment(info.time).inside)", isQuiet: true)
                tiles.add(Part(box: large, name: "", look: .drawn { box, isOver in if isOver { outline(box, 20, Hue.cream.accent, 4) } }, spoken: spoken, run: go))
                continue
            }
            tiles.add(Part(box: NSRect(x: list.minX + edge, y: y, width: list.width - 2 * edge, height: high), name: "", look: .drawn { box, isOver in
                if isOver { fill(box, 12, theme.selected) }
                let text = facts == nil ? 12 : CGFloat(100), middle = box.midY
                if let facts { Type(size: 26, weight: .bold, spacing: -0.05).draw("\(facts.complete)%", in: NSRect(x: box.minX + 12, y: box.minY, width: 88, height: box.height), theme.text) }
                Type(size: 15, weight: .semibold).draw("Slot \(info.number)", in: NSRect(x: box.minX + text, y: middle - 21, width: 180, height: 20), theme.text)
                Type.plain.draw(facts.map { "\($0.time.big), \($0.act)" } ?? percent, in: NSRect(x: box.minX + text, y: middle + 1, width: 180, height: 18), theme.second)
                Type(align: .right).draw(when, in: NSRect(x: box.maxX - 172, y: box.minY, width: 160, height: box.height), theme.second)
            }, spoken: spoken, run: go))
            y += high
        }
    }

    /// After a save: what went in, and that the old one is still there.
    func saved(_ note: Session.Note, _ done: (big: String, kept: String, things: [Int])) -> Content {
        let hue = Hue.lilac, width = min(680, root.bounds.width - 40), pad: CGFloat = 24, sheet = session.draft?.sheet
        var tiles = Tiles(motion), close = Part.quiet("×", NSRect(x: width - 44, y: 12, width: 32, height: 32), Type(size: 18, align: .center), hue.text, spoken: "Close message") { [weak self] in self?.session.note = nil }
        close.hue = hue
        let room = width - pad - 52, type = Type.sentence.fitting(done.big, NSSize(width: room, height: 74), most: 32, least: 20)
        let wide = min(room, type.measure(done.big).width), high = type.measure(done.big, width: room).height
        tiles.words(done.big, NSRect(x: pad, y: 18, width: room, height: high), type, hue.text, spoken: note.text)
        for (n, i) in done.things.prefix(max(0, Int((room - wide - 12) / 42))).enumerated() {
            guard let sheet, let picture = book.things[i].picture(for: sheet[i]) else { continue }
            tiles.add(Part(box: NSRect(x: pad + room - 36 - CGFloat(n) * 42, y: 18, width: 36, height: 36), name: "", look: .drawn { [motion, pictures] box, _ in
                let way = motion.way(0.2 + 0.05 * Double(n), 0.38), box = box.insetBy(dx: 9 * (1 - way), dy: 9 * (1 - way))
                fill(box, 8, hue.text.withAlphaComponent(way))
                pictures.draw(picture, in: box.insetBy(dx: 2, dy: 2), alpha: way)
            }))
        }
        let buttons = note.buttons.map { button in (button.name, { [weak self] in self?.session.note = nil; button.run() }) as Tiles.Button }
        let taken = buttons.isEmpty ? 0 : Tiles.width(buttons) + 16, y = 18 + high + 8
        let small = Type(size: 15, lines: 0), below = small.measure(done.kept, width: width - 2 * pad - taken).height, line = max(buttons.isEmpty ? 0 : 32, below)
        tiles.words(done.kept, NSRect(x: pad, y: y + (line - below) / 2, width: width - 2 * pad - taken, height: below), small, hue.text, spoken: "")
        tiles.buttons(buttons, x: width - pad + 16 - taken, bottom: y + line, hue, main: false)
        tiles.add(close)
        let height = y + line + 20
        return (tiles.parts, NSRect(x: (root.bounds.width - width) / 2, y: root.bounds.height - (session.place == .open ? Screen.stripHeight : 20) - 12 - height, width: width, height: height), .lilac)
    }
}

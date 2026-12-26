import AppKit
import Core
import Editor
import Files

struct Stack {
    var parts: [Part] = []
    var y: CGFloat
    let x: CGFloat, width: CGFloat

    init(_ width: CGFloat, padding: CGFloat) {
        (y, x) = (padding, padding)
        self.width = width - 2 * padding
    }

    mutating func text(_ words: String, _ type: Type = .plain, _ color: NSColor? = nil, gap: CGFloat = 0) {
        guard !words.isEmpty else { return }
        var type = type
        type.lines = 0
        let height = type.measure(words, width: width).height
        y += gap
        parts.append(.words(words, NSRect(x: x, y: y, width: width, height: height + 2), type, color))
        y += height + 2
    }

    mutating func row(_ height: CGFloat, gap: CGFloat = 6, between: CGFloat = 6, _ make: [(NSRect) -> Part]) {
        y += gap
        let wide = (width - between * CGFloat(make.count - 1)) / CGFloat(make.count)
        for (i, make) in make.enumerated() { parts.append(make(NSRect(x: x + CGFloat(i) * (wide + between), y: y, width: wide, height: height))) }
        y += height
    }

    mutating func button(_ name: String, main: Bool = false, enabled: Bool = true, gap: CGFloat = 6, _ run: @escaping () -> Void) {
        row(32, gap: gap, [{ .button(name, $0, main: main, enabled: enabled, run) }])
    }
}

extension Screen {
    enum Look { case plain, panel, list, inverse, lilac }
    typealias Content = (parts: [Part], box: NSRect, look: Look)

    func content(_ level: Level) -> Content? {
        let isOpen = session.place == .open
        return switch level {
        case .pop: isOpen ? popContent() : nil
        case .hint: isOpen ? hint() : nil
        case .tip: isOpen ? tip() : nil
        case .note: session.note.flatMap { note in dialog == nil ? note.done.map { saved(note, $0) } ?? self.note(note) : nil }
        case .ask: session.isAsking ? ask() : nil
        case .full: isOpen ? nil : full()
        case .dialog: dialog.map(content)
        }
    }

    private func beside(_ thing: NSRect, _ size: NSSize) -> NSRect {
        let bottom = root.bounds.height - Screen.stripHeight - 6
        var y = thing.maxY + 8
        if y + size.height > bottom { y = max(Screen.barHeight, thing.minY - size.height - 8) }
        return NSRect(origin: NSPoint(x: min(max(12, thing.minX), root.bounds.width - 12 - size.width), y: y), size: size)
    }

    private func popContent() -> Content? {
        switch pop {
        case .slots?: slotList()
        case .section(let i)?: groupList(i)
        case .crest(let i)?: crest(i)
        case .values?: valueList()
        case .overview?: overview()
        case nil: nil
        }
    }

    private func slotList() -> Content {
        var stack = Stack(304, padding: 6)
        for info in opened {
            let go = { [weak self] () -> Void in self?.go(to: info.number) }
            stack.row(68, gap: 0, [{ self.slotRow(info, $0, go) }])
        }
        return (stack.parts, NSRect(x: 84, y: Screen.barHeight - 2, width: 304, height: stack.y + 6), .panel)
    }

    func go(to slot: Int) {
        pop = nil
        dialog = nil
        shutEditor()
        session.open(slot)
        window.makeFirstResponder(session.place == .open ? board : floats[.full])
        update()
    }

    private func slotRow(_ info: Session.SlotInfo, _ box: NSRect, _ run: @escaping () -> Void) -> Part {
        let isHere = info.number == session.number, isUnsaved = session.unsaved.contains(info.number)
        let percent = info.sheet.map { "\($0.completion)% complete" } ?? (info.isEmpty ? "Empty" : "Can’t be read")
        let when = isUnsaved ? "Changes not saved" : info.isEmpty ? "" : Moment(info.time).words, image = thumbs.draw(info.sheet)
        return Part(box: box, name: "Slot \(info.number)", look: .drawn { box, isOver in
            if isOver || isHere { fill(box, 8, theme.selected) }
            image.draw(in: NSRect(x: box.minX + 8, y: box.minY + 8, width: 104, height: 52), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            let x = box.minX + 126, width = box.maxX - x - 6
            Type.strong.draw("Slot \(info.number)", in: NSRect(x: x, y: box.minY + 8, width: width, height: 17), theme.text)
            Type.plain.draw(percent, in: NSRect(x: x, y: box.minY + 26, width: width, height: 17), theme.second)
            Type.plain.draw(when, in: NSRect(x: x, y: box.minY + 44, width: width, height: 17), isUnsaved ? theme.main : theme.second)
        }, spoken: ["Slot \(info.number)", percent, when].filter { !$0.isEmpty }.joined(separator: ", "), isOn: isHere, run: run)
    }

    private func groupList(_ i: Int) -> Content {
        let section = book.sections[i], sheet = session.sheet!
        var stack = Stack(300, padding: 6)
        for (index, group) in section.groups.enumerated() {
            let missing = group.things.filter { !book.has($0, sheet) }.count, switches = group.things.filter { book.things[$0].isSwitch && sheet[$0] > 0 }
            let row = NSRect(x: 6, y: stack.y, width: 288, height: 36), over = { [weak self] () -> Void in self?.hover(index) }
            stack.parts.append(Part(box: row, name: "", look: .row, isOn: hoveredGroup == index ? true : nil, isQuiet: true, over: over, run: { [weak self] in self?.hover(index) }))
            stack.parts.append(.words(group.name, NSRect(x: 16, y: stack.y, width: 130, height: 36)))
            stack.parts.append(.words("\(group.things.count - missing) of \(group.things.count)", NSRect(x: 146, y: stack.y, width: 66, height: 36), Type(align: .right), theme.third))
            if session.seen == nil {
                let box = NSRect(x: 220, y: stack.y + 5, width: 68, height: 26)
                let (name, spoken) = missing > 0 ? ("Add \(missing)", "Add \(missing) to \(group.name)") : switches.isEmpty ? ("All here", "\(group.name), all here") : ("Take all", "Take all \(group.name)")
                stack.parts.append(.button(name, box, enabled: missing > 0 || !switches.isEmpty, spoken: spoken) { [weak self] in
                    missing > 0 ? self?.session.give(group.things, group.name) : self?.session.take(group.things, group.name)
                })
                stack.parts[stack.parts.count - 1].over = over
            }
            stack.y += 36
        }
        let head = heads[i].convert(heads[i].bounds, to: root), size = NSSize(width: 300, height: stack.y + 6)
        let x = head.maxX + 8 + size.width < root.bounds.width ? head.maxX + 8 : head.minX - size.width - 4
        return (stack.parts, NSRect(origin: NSPoint(x: x, y: max(Screen.barHeight, min(head.minY, root.bounds.height - Screen.stripHeight - size.height - 6))), size: size), .panel)
    }

    func hover(_ group: Int?) {
        guard hoveredGroup != group else { return }
        hoveredGroup = group
        update()
    }

    private func crest(_ i: Int) -> Content {
        let thing = book.things[i], slots = book.slots(of: i), sheet = session.sheet!, was = session.draft!.was, isPast = session.seen != nil, has = sheet[i] > 0
        let isVest: Bool = if case .vest = thing.kind { true } else { false }
        var stack = Stack(316, padding: 16)
        stack.parts.append(.words(thing.name, NSRect(x: 16, y: 14, width: 250, height: 28), Type(size: 20)))
        stack.y = 44
        stack.text(thing.about, .plain, theme.second)
        let art = book.things[..<i].filter { if case .crest = $0.kind { true } else { false } }.count
        let top = stack.y + 8, middle = NSPoint(x: 158, y: top + 135)
        stack.parts.append(Part(box: NSRect(x: middle.x - 65, y: middle.y - 65, width: 130, height: 130), name: thing.name, look: .drawn { [pictures] box, _ in
            if isVest { return pictures.draw(thing.pictures.first, in: box.insetBy(dx: 25, dy: 25), alpha: has ? 1 : 0.4) }
            // The picture is white, so on a white panel it needs something dark behind it.
            if !theme.isDark { fill(box.insetBy(dx: -8, dy: -8), 73, theme.tile) }
            guard let image = pictures.crest(art), let context = NSGraphicsContext.current?.cgContext else { return }
            Pictures.draw(image, in: box, context, has ? 1 : 0.4)
        }, isQuiet: true))
        for (slot, type) in slots.enumerated() {
            let turn = (-90 + 360 / Double(slots.count) * Double(slot)) * .pi / 180, isShut = sheet[.open(crest: i, slot)].number == 0
            let at = isVest ? NSPoint(x: middle.x, y: middle.y + 90) : NSPoint(x: middle.x + cos(turn) * 112, y: middle.y + sin(turn) * 112)
            let tool = book.tool(sheet[.slot(crest: i, slot)].text), isChosen = slotAt == slot
            let isNew = [Key.slot(crest: i, slot), .open(crest: i, slot)].contains { sheet[$0] != was[$0] }
            let inside = isShut ? "closed" : tool.map { book.things[$0].name } ?? "empty"
            stack.parts.append(Part(box: NSRect(x: at.x - 23, y: at.y - 23, width: 46, height: 46), name: "", look: .drawn { [pictures, book] box, isOver in
                if !isShut { fill(box, 23, isOver ? theme.edge : theme.tile) }
                outline(box, 23, theme.types[type], 2, dash: isShut ? [4, 3] : [])
                if isNew { outline(box.insetBy(dx: -4, dy: -4), 27, isPast ? theme.past : theme.main, 3) }
                if isChosen { outline(box.insetBy(dx: -5, dy: -5), 28, theme.text, 2) }
                if isShut { lock(NSPoint(x: box.midX, y: box.midY), theme.second) } else if let tool { pictures.draw(book.things[tool].pictures.first, in: box.insetBy(dx: 6, dy: 6)) }
            }, spoken: "\(tray[type]) slot \(slot + 1), \(inside)", isOn: isChosen, isEnabled: !isPast, run: { [weak self] in
                guard let self else { return }
                slotAt = slotAt == slot ? nil : slot
                update()
            }))
        }
        stack.y = top + 270 + 8
        var say = has ? "" : isVest ? "Hornet doesn’t have this yet" : "Hornet doesn’t have this crest"
        var isShut = false, tool = ""
        if let slotAt {
            let kind = slots[slotAt] == 3 ? "a Silk Skill" : slots[slotAt] == 0 ? "an Attack tool" : slots[slotAt] == 1 ? "a Defend tool" : "an Explore tool"
            isShut = sheet[.open(crest: i, slotAt)].number == 0
            tool = sheet[.slot(crest: i, slotAt)].text
            say = isShut ? "This slot is closed" : tool.isEmpty ? "Pick \(kind) on the board" : "\(book.words(.slot(crest: i, slotAt), .text(tool))). Pick \(kind) to swap it"
        }
        stack.parts.append(.words(say, NSRect(x: 16, y: stack.y, width: 284, height: 20), .centre, theme.second))
        stack.y += 26
        if !isPast {
            let name = thing.name, session = session
            if let slotAt {
                if isShut, !isVest { stack.button("Open the slot") { session.apply([(.open(crest: i, slotAt), .number(1))], "a new slot") } } else {
                    stack.button("Take it out", enabled: !tool.isEmpty) { session.apply([(.slot(crest: i, slotAt), .text(""))], "an empty slot") }
                }
            } else if isVest { stack.button(has ? "Take it" : "Give it") { session.set(i, has ? 0 : 1) } } else {
                let isWorn = sheet.worn == thing.id
                stack.row(32, between: 8, [
                    { .button(has ? "Take the crest" : "Give the crest", $0) { session.set(i, has ? 0 : 1) } },
                    { .button(isWorn ? "Worn now" : "Wear it", $0, enabled: has && !isWorn) { session.apply([(.worn, .text(thing.id))], name) } },
                ])
            }
        }
        stack.parts.append(.quiet("×", NSRect(x: 274, y: 14, width: 28, height: 28), Type(size: 17, align: .center), theme.second, spoken: "Close") { [weak self] in self?.escape() })
        // Beside the column, so that the tools to pick from stay in view.
        let tile = board.convert(board.box(i), to: root), height = stack.y + 16
        let left = heads.map { $0.convert($0.bounds, to: root) }.first { $0.minX <= tile.minX && tile.maxX <= $0.maxX }!.maxX + 12
        return (stack.parts, NSRect(x: min(left, root.bounds.width - 328), y: max(Screen.barHeight, min(tile.midY - height / 2, root.bounds.height - Screen.stripHeight - height - 6)), width: 316, height: height), .panel)
    }

    private func valueList() -> Content {
        let names = fields, player = session.draft!.now, rows = 14, width: CGFloat = 420
        listFrom = min(listFrom, max(0, names.count - rows))
        if let field, let at = names.firstIndex(of: field), !(listFrom..<listFrom + rows).contains(at) { listFrom = min(at, max(0, names.count - rows)) }
        var stack = Stack(width, padding: 6)
        stack.parts.append(.words("Other values in the save", NSRect(x: 16, y: 6, width: 240, height: 32), .strong))
        stack.parts.append(.words(count(names.count, "value"), NSRect(x: 250, y: 6, width: 120, height: 32), Type(align: .right), theme.third))
        stack.y = 40
        for name in names.dropFirst(listFrom).prefix(rows) {
            let value = book.value(.field(name), in: player).text, isNew = session.draft!.oldValue(.field(name)).text != value, isTyped = field == name
            let row = NSRect(x: 6, y: stack.y, width: width - 12, height: 28)
            stack.parts.append(Part(box: row, name: "", look: .row, spoken: "\(name), \(value)", isEnabled: session.seen == nil, run: { [weak self] in self?.editField(name) }))
            var type = Type.plain
            stack.parts.append(Part(box: NSRect(x: 16, y: stack.y, width: 270, height: 28), name: name, look: .words(type, theme.text), isQuiet: true))
            type.align = .right
            if isTyped {
                stack.parts.append(Part(box: NSRect(x: 290, y: stack.y + 1, width: 118, height: 26), name: "", look: .drawn { box, _ in outline(box, 6, theme.text) }))
            } else {
                stack.parts.append(Part(box: NSRect(x: 290, y: stack.y, width: 114, height: 28), name: value.isEmpty ? "Empty" : value, look: .words(type, isNew ? theme.main : theme.second), isQuiet: true))
            }
            stack.y += 28
        }
        if names.isEmpty { stack.parts.append(.words("Nothing is called “\(query)”", NSRect(x: 16, y: stack.y, width: 380, height: 28), .plain, theme.second)); stack.y += 28 }
        if names.count > rows {
            let last = min(names.count, listFrom + rows)
            stack.parts.append(.words("\(listFrom + 1) to \(last)", NSRect(x: 16, y: stack.y + 4, width: 160, height: 28), .plain, theme.third))
            stack.parts.append(.button("Earlier", NSRect(x: width - 172, y: stack.y + 5, width: 78, height: 26), enabled: listFrom > 0) { [weak self] in self?.turnPage(-rows) })
            stack.parts.append(.button("Later", NSRect(x: width - 88, y: stack.y + 5, width: 78, height: 26), enabled: last < names.count) { [weak self] in self?.turnPage(rows) })
            stack.y += 36
        }
        stack.parts.append(.quiet("×", NSRect(x: width - 38, y: 8, width: 28, height: 28), Type(size: 17, align: .center), theme.second, spoken: "Close") { [weak self] in self?.escape() })
        let place = find.convert(find.bounds, to: root)
        return (stack.parts, NSRect(x: min(place.maxX + 24, root.bounds.width - 12) - width, y: Screen.barHeight, width: width, height: stack.y + 6), .list)
    }

    private func turnPage(_ by: Int) {
        field = nil
        listFrom = max(0, listFrom + by)
        update()
    }

    private func hint() -> Content? {
        guard !query.isEmpty, pop != .values else { return nil }
        let others = command == nil ? fields.count : 0, place = find.convert(find.bounds, to: root)
        let words = command.map { "Return sets \(book.things[$0.thing].name) to \(grouped($0.number))" }
            ?? (hits.isEmpty && others == 0 ? "Nothing is called “\(query)”" : others > 0 && query.count > 2 ? "Show \(others == 1 ? "1 other value" : "\(others) other values") in the save" : nil)
        guard let words else { return nil }
        let width = Type.plain.measure(words).width + 28, box = NSRect(x: 0, y: 0, width: width, height: 34)
        let part = others > 0 ? Part.quiet(words, box.insetBy(dx: 4, dy: 4), .centre, theme.back) { [weak self] in self?.toggle(.values) } : .words(words, box, .centre, theme.back)
        return ([part], NSRect(x: place.maxX + 26 - width, y: Screen.barHeight - 4, width: width, height: 34), .inverse)
    }

    private func tip() -> Content? {
        guard let i = editing ?? pointed, pop == nil || slotAt != nil || hoveredGroup != nil, let sheet = session.sheet, let draft = session.draft else { return nil }
        let thing = book.things[i], value = sheet[i], ink = theme.back
        var stack = Stack(236, padding: 12)
        stack.y = 10
        stack.text(thing.name, Type(size: 15, weight: .semibold), ink)
        stack.text(thing.about.isEmpty ? thing.group : thing.about, .plain, ink.withAlphaComponent(0.8))
        if editing == nil {
            let isPast = session.seen != nil, other = isPast ? draft.sheet[i] : draft.was[i]
            var words = thing.words(value)
            if value != other { words += (isPast ? ", now " : ", was ") + (thing.isSwitch ? thing.words(other).lowercased() : thing.words(other)) }
            stack.text(words, Type(size: 14), ink, gap: 6)
            if value != other, !isPast { stack.text("Not saved yet", .plain, ink.withAlphaComponent(0.8)) }
        } else if let choices = thing.choices {
            let isWide = choices.map { Type.plain.measure($0).width + 14 }.max()! * CGFloat(choices.count) + 6 * CGFloat(choices.count - 1) > stack.width
            let make = choices.enumerated().map { n, name in
                let set = { [weak self] () -> Void in self?.session.set(i, n); self?.shutEditor() }
                return { (box: NSRect) -> Part in
                    var part = Part.button(name, box, set)
                    part.isOn = n == value
                    return part
                }
            }
            if isWide { make.forEach { stack.row(30, [$0]) } } else { stack.row(30, gap: 10, make) }
        } else {
            let range = thing.range, limit = book.limit(i, in: draft.now), isTime = thing.kind == .time
            stack.row(34, gap: 10, [{ box in Part(box: box, name: "", look: .drawn { box, _ in outline(NSRect(x: box.minX + 40, y: box.minY, width: box.width - 80, height: 34), 6, theme.third) }) }])
            let y = stack.y - 34
            stack.parts.append(.button("−", NSRect(x: stack.x, y: y, width: 34, height: 34), spoken: "Less") { [weak self] in self?.nudge(isTime ? -60 : -1) })
            stack.parts.append(.button("+", NSRect(x: stack.x + stack.width - 34, y: y, width: 34, height: 34), spoken: "More") { [weak self] in self?.nudge(isTime ? 60 : 1) })
            var quick: [Int] = []
            for number in [range.lowerBound, thing.goal ?? limit ?? 1000, limit ?? (thing.goal == nil ? 9999 : range.lowerBound)] where !quick.contains(number) { quick.append(number) }
            stack.row(30, quick.sorted().map { n in
                let set = { [weak self] () -> Void in
                    self?.number.stringValue = "\(n)"
                    self?.commit()
                    self?.shutEditor()
                }
                return { .button(grouped(n), $0, set) }
            })
            if isTime { stack.text("In minutes. \(grouped(value)) is \(thing.words(value))", .plain, ink.withAlphaComponent(0.8), gap: 8) }
            if case .level = thing.kind {} else if let limit { stack.text("The game carries \(grouped(limit)) at most", .plain, ink.withAlphaComponent(0.8), gap: 8) }
        }
        return (stack.parts, beside(board.convert(board.box(i), to: root), NSSize(width: 236, height: stack.y + 10)), .inverse)
    }

    func placeFields(_ level: Level, _ panel: Panel) {
        func place(_ field: Field, _ box: NSRect, _ size: CGFloat, _ color: NSColor, _ name: String) {
            field.frame = box
            field.font = .systemFont(ofSize: size)
            field.dress(color, theme.third)
            field.called = name
            if field.superview !== panel { panel.addSubview(field) }
        }
        switch level {
        case .tip:
            if let editing, book.things[editing].choices == nil, let less = panel.parts.first(where: { $0.spoken == "Less" })?.box {
                refresh(editing)
                place(number, NSRect(x: less.maxX + 12, y: less.minY + 7, width: 236 - 24 - 80 - 12, height: 21), 16, theme.back, book.things[editing].name)
            } else { number.removeFromSuperview() }
        case .pop:
            if let field, pop == .values, let row = panel.parts.first(where: { $0.spoken?.hasPrefix(field + ",") == true })?.box {
                place(text, NSRect(x: 296, y: row.minY + 6, width: 106, height: 17), 13, theme.text, field)
            } else if text.superview === panel { text.removeFromSuperview() }
        case .dialog:
            if case .name? = dialog { place(text, NSRect(x: 38, y: 99, width: 544, height: 18), 13, theme.text, "Name") } else if text.superview === panel { text.removeFromSuperview() }
        default: break
        }
    }

    private func note(_ note: Session.Note) -> Content {
        let ink = theme.back, most = min(620, root.bounds.width - 40)
        var x = most - 38, parts = [Part.quiet("×", NSRect(x: most - 38, y: 6, width: 32, height: 32), Type(size: 17, align: .center), ink, spoken: "Close message") { [weak self] in self?.session.note = nil }]
        for (name, run) in note.buttons.reversed() {
            let width = Type.plain.measure(name).width + 24
            x -= width + 6
            parts.append(.button(name, NSRect(x: x, y: 6, width: width, height: 32)) { [weak self] in
                self?.session.note = nil
                run()
            })
        }
        let type = Type(size: 14, lines: 0), height = type.measure(note.text, width: x - 28).height
        for i in parts.indices { parts[i].box.origin.y = max(6, (height + 20 - 32) / 2) }
        let whole = max(44, height + 20)
        parts.insert(.words(note.text, NSRect(x: 16, y: (whole - height) / 2, width: x - 24, height: height + 4), type, ink), at: 0)
        return (parts, NSRect(x: (root.bounds.width - most) / 2, y: root.bounds.height - (session.place == .open ? Screen.stripHeight : 20) - 12 - whole, width: most, height: whole), .inverse)
    }

    private func ask() -> Content {
        var stack = Stack(300, padding: 16)
        stack.text("Silksong is open", Type(size: 17))
        stack.text("It writes over the save when you next rest at a bench.", .plain, theme.second, gap: 2)
        stack.button("Save when it quits", main: true, gap: 12) { [weak self] in self?.session.waitForGame() }
        stack.button("She’s at the main menu, save now") { [weak self] in self?.session.saveNow() }
        stack.button("Don’t save") { [weak self] in self?.session.dontSave() }
        return (stack.parts, NSRect(x: root.bounds.width - 320, y: Screen.barHeight, width: 300, height: stack.y + 16), .panel)
    }

    func goBack(to version: Files.Version) {
        guard let at = session.versions.firstIndex(where: { $0.time == version.time && $0.print == version.print }) else { return }
        session.goBack(at)
    }
}

private func lock(_ middle: NSPoint, _ color: NSColor) {
    let body = NSBezierPath(roundedRect: NSRect(x: middle.x - 5, y: middle.y - 1, width: 10, height: 7), xRadius: 1, yRadius: 1)
    let bow = NSBezierPath()
    bow.move(to: NSPoint(x: middle.x - 3, y: middle.y - 1))
    bow.line(to: NSPoint(x: middle.x - 3, y: middle.y - 3))
    bow.appendArc(withCenter: NSPoint(x: middle.x, y: middle.y - 3), radius: 3, startAngle: 180, endAngle: 360)
    bow.line(to: NSPoint(x: middle.x + 3, y: middle.y - 1))
    color.setStroke()
    for path in [body, bow] { path.lineWidth = 1.5; path.stroke() }
}

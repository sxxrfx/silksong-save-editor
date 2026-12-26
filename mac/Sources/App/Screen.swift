import AppKit
import Core
import Editor
import Files

final class Screen: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    enum Pop: Equatable { case slots, section(Int), crest(Int), values, overview }
    enum Dialog: Equatable { case settings, keyboard, about, name(Files.Version), copy, commandLine, closing }

    let session: Session, pictures: Pictures, thumbs: Thumbs, window: Window
    var book: Book { session.book }

    let root = Root(), bar = Panel(), scroll = NSScrollView(), board: Board, strip: Strip, find = Field("Find, or set: rosaries 50000")
    private(set) var heads: [Panel] = []
    enum Level: Int, CaseIterable { case pop, hint, tip, note, ask, full, dialog }
    private(set) var floats: [Level: Panel] = [:]
    private var looks: [Level: Look] = [:]
    private let shade = NSView(), cover = NSView(), landing = Panel()

    var pop: Pop? { didSet { if pop != oldValue { opened = pop == .slots ? session.slots() : []; hoveredGroup = nil; slotAt = nil; listFrom = 0; field = nil } } }
    var dialog: Dialog? { didSet { if dialog != oldValue { chosen = nil; listFrom = 0 } } }
    var slotAt: Int?
    var hoveredGroup: Int?
    var pointed: Int?, editing: Int?
    var field: String?
    private var shown = ""
    var opened: [Session.SlotInfo] = []
    var chosen: Int?
    var listFrom = 0
    var isClosing = false
    private(set) var isClosed = false
    let number = Field(""), text = Field(""), motion = Motion()
    private var isWaiting = false, isFresh = true
    private var sheet: Sheet?

    static let barHeight: CGFloat = 52, stripHeight: CGFloat = 126

    init(_ session: Session, _ pictures: Pictures, isHidden: Bool) {
        self.session = session
        self.pictures = pictures
        board = Board(session.book)
        thumbs = Thumbs(session, board.layout)
        strip = Strip(session, thumbs)
        window = Window(contentRect: Screen.frame(session.settings), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                        backing: .buffered, defer: true)
        super.init()
        window.isReleasedWhenClosed = false
        window.title = "Silksong Save Editor"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // An empty toolbar makes the title bar as high as ours, which puts the three window buttons in the middle of it.
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
        window.minSize = NSSize(width: 900, height: 600)
        window.delegate = self
        window.escape = { [weak self] in self?.escape() }
        root.wantsLayer = true
        root.registerForDraggedTypes([.fileURL])
        window.contentView = root

        scroll.documentView = board
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        heads = book.sections.map { _ in Panel() }
        heads.forEach(board.addSubview)
        [bar, scroll, strip, cover].forEach(root.addSubview)
        bar.addSubview(find)
        bar.isTitleBar = true
        for view in [shade, cover] { view.wantsLayer = true; view.isHidden = true }
        root.addSubview(shade)
        find.delegate = self
        find.called = "Find on the board"
        number.delegate = self
        text.delegate = self
        number.alignment = .center

        root.laysOut = { [weak self] in self?.lay() }
        root.themeChanged = { [weak self] in self?.dress() }
        root.dropped = { [weak self] in self?.session.open(file: $0) }
        root.drags = { [weak self] in self?.drag($0) }
        session.changed = { [weak self] in self?.update() }
        board.pressed = { [weak self] in self?.press($0) }
        board.pointed = { [weak self] in self?.point(at: $0) }
        board.sweeps = { [weak self] i in
            guard let self, session.seen == nil, slotAt == nil, editing == nil, book.things[i].goal != nil, let sheet else { return nil }
            return !book.has(i, sheet)
        }
        board.sweep = { [weak self] in self?.sweep($0, gives: $1) }
        board.says = { [weak self] in self?.says($0) ?? "" }
        strip.looks = { [weak self] in self?.look($0) }
        strip.names = { [weak self] in self?.nameVersion() }
        find.nextKeyView = bar
        bar.nextKeyView = board
        board.nextKeyView = strip
        strip.nextKeyView = find
        dress()
    }

    private static func frame(_ settings: Settings) -> NSRect {
        if let old = settings.frame.map(NSRectFromString), old.width >= 900, NSScreen.screens.contains(where: { $0.frame.intersects(old) }) { return old }
        let screen = NSScreen.main?.visibleFrame ?? .zero
        return NSRect(x: screen.midX - 590, y: screen.midY - 390, width: 1180, height: 780).integral
    }

    func update() {
        guard !isWaiting else { return }
        isWaiting = true
        DispatchQueue.main.async { [weak self] in if self?.isWaiting == true { self?.updateNow() } }
    }

    func updateNow() {
        isWaiting = false
        if session.place != .open {
            pop = nil
            editing = nil
            pointed = nil
        }
        if session.seen != nil { slotAt = nil; editing = nil }
        if isClosing { goOnClosing() }
        lay()
    }

    private func dress() {
        let look = session.settings.look
        let wanted: NSAppearance? = look == .mac ? nil : NSAppearance(named: look == .dark ? .darkAqua : .aqua)
        if window.appearance?.name != wanted?.name { window.appearance = wanted }
        theme = root.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
        isFresh = true
        thumbs.forget()
        update()
    }

    private func lay() {
        let size = root.bounds.size
        guard size.width > 0 else { return }
        root.layer?.backgroundColor = theme.back.cgColor
        cover.layer?.backgroundColor = theme.back.cgColor
        shade.layer?.backgroundColor = NSColor.black.withAlphaComponent(theme.isDark ? 0.6 : 0.35).cgColor
        for view in [shade, cover] { view.frame = root.bounds }

        bar.frame = NSRect(x: 0, y: 0, width: size.width, height: Screen.barHeight)
        strip.frame = NSRect(x: 0, y: size.height - Screen.stripHeight, width: size.width, height: Screen.stripHeight)
        scroll.frame = NSRect(x: 16, y: Screen.barHeight, width: size.width - 20, height: size.height - Screen.barHeight - Screen.stripHeight)
        board.lay(size.width - 40, scroll.frame.height - 4, larger: session.settings.larger)
        sheet = session.sheet
        let isOpen = session.place == .open
        for view in [bar, strip] { view.isHidden = !isOpen }
        // The overview is there instead of the board, for VoiceOver too.
        scroll.isHidden = !isOpen || pop == .overview
        if isOpen, let sheet {
            layBar(sheet)
            layHeads(sheet)
            board.show(book.things.indices.map { session.tile($0, sheet) }, book.things.indices.map { book.things[$0].picture(for: sheet[$0]) }, pictures.sheet,
                       dimmed: dimmed(sheet), all: isFresh)
            isFresh = false
            strip.update()
        }
        for level in Level.allCases { lay(level) }
        window.isDocumentEdited = !session.unsaved.isEmpty
    }

    private func dimmed(_ sheet: Sheet) -> Set<Int>? {
        var lit: Set<Int>
        if case .crest(let crest)? = pop, let slotAt {
            lit = Set(book.things.indices.filter { fits($0, crest, slotAt) && sheet[$0] > 0 })
        } else if case .section(let section)? = pop, let hoveredGroup {
            lit = Set(book.sections[section].groups[hoveredGroup].things)
        } else if !query.isEmpty { lit = Set(hits) } else { return nil }
        return Set(book.things.indices).subtracting(lit)
    }

    func fits(_ tool: Int, _ crest: Int, _ slot: Int) -> Bool {
        if case .tool(let type, _, _, _) = book.things[tool].kind { type == book.slots(of: crest)[slot] } else { false }
    }

    private func layBar(_ sheet: Sheet) {
        let isPast = session.seen != nil, many = session.changes.count, width = bar.bounds.width, middle = Screen.barHeight / 2
        var parts: [Part] = []
        // A small window has no room for all the words, so the shorter ones are shown and VoiceOver still says all.
        func opens(_ new: Pop, _ name: String, or short: String? = nil, _ type: Type, _ color: NSColor, x: CGFloat, most: CGFloat) -> CGFloat {
            let shown = type.measure(name).width + 38 <= most ? name : short ?? name
            let wide = min(most, type.measure(shown).width + 38), isOn = pop == new
            parts.append(Part(box: NSRect(x: x, y: middle - 16, width: wide, height: 32), name: name, look: .drawn { box, isOver in
                if isOver || isOn { fill(box, 16, theme.selected) }
                type.draw(shown, in: NSRect(x: box.minX + 12, y: box.minY, width: box.width - 34, height: box.height), color)
                chevron(NSPoint(x: box.maxX - 15, y: box.midY), color)
            }, run: { [weak self] in self?.toggle(new) }))
            return wide
        }
        let wide = opens(.slots, "Slot \(session.number)", Type(size: 15, weight: .semibold), theme.text, x: 82, most: 200)
        let percent = "\(sheet.completion)% complete", day = session.seenVersion.map { Moment($0.time).words }, words = day.map { "\($0), \(percent)" } ?? percent

        let left = isPast ? "Return to now" : "Undo"
        let right = isPast ? "Go back to this" : session.isWaiting ? "Waiting to save" : session.isBusy ? "Saving" : many > 0 ? "Save \(count(many, "change"))" : "Saved"
        let rightWide = Type.strong.measure(right).width + 30, leftWide = Type.plain.measure(left).width + 30
        var x = width - 20 - rightWide
        let go = Part.button(right, NSRect(x: x, y: middle - 16, width: rightWide, height: 32), main: true, enabled: isPast || many > 0 && !session.isWaiting && !session.isBusy) { [weak self] in
            guard let self else { return }
            isPast ? session.goBack() : session.save()
        }
        x -= leftWide + 12
        let back = Part.button(left, NSRect(x: x, y: middle - 16, width: leftWide, height: 32), enabled: isPast || session.canUndo, spoken: isPast ? left : session.undoName) { [weak self] in
            guard let self else { return }
            isPast ? session.look(nil) : session.undo()
        }
        x -= 230 + 14
        let place = NSRect(x: x, y: middle - 16, width: 230, height: 32)
        _ = opens(.overview, words, or: day, Type(size: 14), isPast ? theme.past : theme.second, x: 82 + wide + 4, most: max(0, x - 100 - wide))
        parts.append(Part(box: place, name: "", look: .drawn { box, _ in outline(box, 16, theme.edge) }))
        if !find.stringValue.isEmpty {
            parts.append(.quiet("×", NSRect(x: place.maxX - 28, y: middle - 12, width: 24, height: 24), .centre, theme.second, spoken: "Clear") { [weak self] in self?.search("") })
        }
        find.frame = NSRect(x: place.minX + 13, y: middle - 8, width: place.width - 42, height: 17)
        find.dress(theme.text, theme.third)
        parts += [back, go]
        bar.parts = parts
    }

    private func layHeads(_ sheet: Sheet) {
        for (i, section) in book.sections.enumerated() {
            let place = board.layout.sections[i], things = section.things, missing = things.filter { !book.has($0, sheet) }.count
            let head = heads[i]
            head.frame = NSRect(x: place.x - 6, y: place.y, width: place.width + 6, height: 28)
            let strong = Type(size: 14, weight: .semibold), wide = strong.measure(section.name).width + 12
            var title = Part.quiet(section.name, NSRect(x: 0, y: 1, width: wide, height: 24), strong) { [weak self] in self?.toggle(.section(i)) }
            title.isOn = pop == .section(i)
            var parts = [title]
            let tally = "\(things.count - missing) of \(things.count)", add = "Add \(missing)", addWide = Type.plain.measure(add).width + 12
            let isAdding = missing > 0 && session.seen == nil
            if wide + 2 + Type.plain.measure(tally).width <= head.bounds.width + 4 - (isAdding ? addWide : 0) {
                parts.append(.words(tally, NSRect(x: wide + 2, y: 1, width: 80, height: 24), .plain, theme.third))
            }
            if isAdding {
                parts.append(.quiet(add, NSRect(x: head.bounds.width - addWide + 4, y: 1, width: addWide, height: 24), .plain, theme.main, spoken: "\(add) to \(section.name)") { [weak self] in
                    self?.session.give(things, section.name)
                })
            }
            head.parts = parts
        }
    }

    private func lay(_ level: Level) {
        guard let (parts, box, look) = content(level) else {
            let old = floats.removeValue(forKey: level)
            let hadKeys = old != nil && isInside(window.firstResponder, old!)
            old?.removeFromSuperview()
            if hadKeys { window.makeFirstResponder(session.place == .open ? board : nil) }
            if level == .full { cover.isHidden = true }
            if level == .dialog { shade.isHidden = true }
            return
        }
        if let old = floats[level], looks[level] != look { floats[level] = nil; old.removeFromSuperview() }
        let isNew = floats[level] == nil, panel = floats[level] ?? (look == .list ? List() : Panel())
        looks[level] = look
        panel.isInverse = look == .inverse
        panel.frame = box.integral
        switch look {
        case .plain: panel.back = level == .full ? theme.back : nil
        case .panel, .list: panel.floats(theme.panel)
        case .inverse: panel.floats(theme.text, edge: false)
        case .lilac: panel.floats(Hue.lilac.back, 20, edge: false)
        }
        panel.parts = parts
        if level == .pop { panel.left = { [weak self] in self?.hover(nil) } }
        (panel as? List)?.scrolls = { [weak self] in self?.scrollList($0) }
        if isNew {
            floats[level] = panel
            if level == .full { cover.isHidden = false }
            if level == .dialog {
                shade.isHidden = false
                root.addSubview(shade)
                panel.setAccessibilityModal(true)
            }
            let above = Level.allCases.filter { $0.rawValue > level.rawValue }.compactMap { floats[$0] }.first
            root.addSubview(panel, positioned: above == nil ? .above : .below, relativeTo: above)
            if level == .full { root.addSubview(cover, positioned: .below, relativeTo: panel) }
            if [.dialog, .ask, .full].contains(level) || level == .pop && find.currentEditor() == nil { window.makeFirstResponder(panel) }
        }
        switch level {
        case .pop where pop == .overview: motion.begin("overview \(session.number)", in: panel)
        case .note where look == .lilac: motion.begin("saved \(session.saved)", in: panel)
        case .full: motion.begin("\(session.place) \(session.number)", in: panel)
        default: break
        }
        placeFields(level, panel)
    }

    func isInside(_ responder: NSResponder?, _ view: NSView) -> Bool {
        guard var at = responder as? NSView else { return false }
        if let editor = at as? NSText, let owner = editor.delegate as? NSView { at = owner }
        return at.isDescendant(of: view)
    }

    private func drag(_ isOver: Bool) {
        guard isOver, session.saves != nil else { return landing.removeFromSuperview() }
        landing.frame = root.bounds.insetBy(dx: 8, dy: 8)
        landing.floats(Hue.lilac.back, 20, edge: false)
        let words = "Let go to add this file as a new version", type = Type.sentence.fitting(words, landing.bounds.insetBy(dx: 34, dy: 34).size, most: 96)
        landing.parts = [.words(words, landing.bounds.insetBy(dx: 34, dy: 34), type, Hue.lilac.text)]
        root.addSubview(landing)
    }

    var query: String { find.stringValue.trimmingCharacters(in: .whitespaces) }
    var command: (thing: Int, number: Int)? { book.command(query) }
    var hits: [Int] {
        if let command { return [command.thing] }
        return book.find(query)
    }

    var fields: [String] {
        guard let player = session.draft?.now else { return [] }
        let words = query.lowercased().split(separator: " ")
        return book.fields(in: player).filter { name in words.allSatisfy { name.lowercased().contains($0) } }
    }

    func search(_ words: String) {
        find.stringValue = words
        searched()
    }

    private func searched() {
        editing = nil
        pointed = nil
        listFrom = 0
        if !query.isEmpty, pop != .values { pop = nil }
        updateNow()
    }

    func controlTextDidChange(_ note: Notification) {
        if note.object as? NSTextField === find { searched() }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline):
            if control === find { runFind() } else if control === number { commit(); shutEditor() } else { floats[.dialog] == nil ? commitField() : pressMain() }
        case #selector(NSResponder.cancelOperation): escape()
        case #selector(NSResponder.moveUp) where control === number: nudge(1)
        case #selector(NSResponder.moveDown) where control === number: nudge(-1)
        case #selector(NSResponder.moveDown) where control === find: if let first = hits.first { show(first) }
        default: return false
        }
        return true
    }

    private func runFind() {
        if let command {
            session.set(command.thing, command.number)
            find.stringValue = ""
            show(command.thing)
        } else if let first = hits.first, !query.isEmpty {
            find.stringValue = ""
            show(first)
        } else if let first = fields.first, !query.isEmpty { editField(first) }
        updateNow()
    }

    func show(_ i: Int) {
        window.makeFirstResponder(board)
        board.move(to: i)
        pointed = i
        updateNow()
    }

    func says(_ i: Int) -> String {
        guard let sheet else { return book.things[i].name }
        let isWorn = sheet.worn == book.things[i].id && !book.slots(of: i).isEmpty
        return "\(book.things[i].name), \(book.things[i].words(sheet[i]))\(isWorn ? ", worn" : "")\(session.tile(i, sheet).ring == .change ? ", not saved yet" : "")"
    }

    func press(_ i: Int) {
        let thing = book.things[i]
        if case .crest(let crest)? = pop, let slot = slotAt { return put(i, crest, slot) }
        if editing != nil { shutEditor() }
        pointed = i
        if pop == .slots || pop == .values { pop = nil }
        if case .section? = pop { pop = nil }
        if session.seen != nil { session.bringBack(i) } else if !book.slots(of: i).isEmpty {
            pointed = nil
            pop = pop == .crest(i) ? nil : .crest(i)
        } else {
            pop = nil
            if thing.isSwitch { session.set(i, session.sheet![i] == 0 ? 1 : 0) } else { edit(i) }
        }
        updateNow()
    }

    private func sweep(_ i: Int, gives: Bool) {
        guard let sheet = session.draft?.sheet, book.things[i].goal != nil else { return }
        if gives, !book.has(i, sheet) { session.give([i], book.things[i].name) }
        if !gives, book.has(i, sheet), book.things[i].isSwitch { session.set(i, 0) }
    }

    private func point(at i: Int?) {
        guard editing == nil, i != pointed else { return }
        pointed = i
        lay(.tip)
    }

    func look(_ index: Int?) {
        if pop != .overview { pop = nil }
        editing = nil
        pointed = nil
        window.makeFirstResponder(strip)
        session.look(index)
        update()
    }

    func toggle(_ new: Pop) {
        shutEditor()
        pointed = nil
        pop = pop == new ? nil : new
        updateNow()
    }

    private func put(_ i: Int, _ crest: Int, _ slot: Int) {
        guard let draft = session.draft, fits(i, crest, slot), draft.sheet[i] > 0 else { return }
        let id = book.things[i].id
        let old = book.slots(of: crest).indices.filter { $0 != slot && draft.sheet[.slot(crest: crest, $0)].text == id }
        slotAt = nil
        session.apply(old.map { (.slot(crest: crest, $0), .text("")) } + [(.slot(crest: crest, slot), .text(id))], book.things[i].name)
        updateNow()
        floats[.pop].map { _ = window.makeFirstResponder($0) }
    }

    private func edit(_ i: Int) {
        editing = i
        pointed = i
        showNumber(i)
        updateNow()
        if number.superview != nil { window.makeFirstResponder(number); number.selectText(nil) } else { floats[.tip].map { _ = window.makeFirstResponder($0) } }
    }

    private func showNumber(_ i: Int) {
        shown = "\(session.sheet![i])"
        number.stringValue = shown
    }

    /// The game may have saved another number since this one was opened.
    func refresh(_ i: Int) { if number.stringValue == shown, shown != "\(session.sheet![i])" { showNumber(i) } }

    func commit() {
        guard let i = editing, number.superview != nil, number.stringValue != shown else { return }
        session.set(i, typed: number.stringValue)
        showNumber(i)
    }

    func nudge(_ by: Int) {
        guard let i = editing else { return }
        let range = book.things[i].range, old = Int(number.stringValue.filter(\.isNumber)) ?? 0
        number.stringValue = "\(min(max(old + by, range.lowerBound), range.upperBound))"
        commit()
        updateNow()
    }

    func shutEditor() {
        guard editing != nil else { return }
        let hadKeys = floats[.tip].map { isInside(window.firstResponder, $0) } ?? false
        editing = nil
        pointed = nil
        number.removeFromSuperview()
        if hadKeys { window.makeFirstResponder(board) }
        updateNow()
    }

    func editField(_ name: String) {
        pop = .values
        field = name
        shown = session.draft?.value(.field(name)).text ?? ""
        text.stringValue = shown
        updateNow()
        if text.superview != nil { window.makeFirstResponder(text); text.selectText(nil) }
    }

    func commitField() {
        guard let name = field, let player = session.draft?.now else { return }
        if text.stringValue != shown {
            guard let fits = book.fitting(text.stringValue, for: name, in: player) else {
                session.note = Session.Note(text: "“\(text.stringValue)” doesn’t fit \(name).", isTrouble: true)
                return
            }
            session.apply([(.field(name), .text(fits))], name)
        }
        field = nil
        updateNow()
        window.makeFirstResponder(floats[.pop])
    }

    func pressedOutside(_ view: NSView?) {
        if editing != nil, view.map({ !isInside($0, floats[.tip] ?? board) && !($0 === board) }) ?? true { commit(); shutEditor() }
        if session.note?.done != nil, view.map({ !isInside($0, floats[.note] ?? bar) }) ?? true { session.note = nil }
        if pop != nil, pop != .overview, slotAt == nil, let view, !isInside(view, floats[.pop] ?? bar), view !== board, !heads.contains(where: { $0 === view }), view !== bar, view !== find,
           floats[.dialog] == nil, floats[.note].map({ !isInside(view, $0) }) ?? true { pop = nil; update() }
    }

    func escape() {
        if dialog != nil { if dialog != .closing || !isClosing { dialog = nil } } else if session.isAsking { session.dontSave() } else if field != nil {
            field = nil
            window.makeFirstResponder(floats[.pop])
        } else if slotAt != nil { slotAt = nil } else if editing != nil { return shutEditor() } else if pop != nil { pop = nil; window.makeFirstResponder(board) } else if !find.stringValue.isEmpty {
            find.stringValue = ""
            window.makeFirstResponder(board)
        } else if session.seen != nil { session.look(nil) } else if pointed != nil { pointed = nil } else if find.currentEditor() != nil { window.makeFirstResponder(board) }
        updateNow()
    }

    func pressMain() {
        for level in [Level.dialog, .ask, .full] {
            if let part = floats[level]?.parts.first(where: { if case .main = $0.look { $0.isEnabled } else { false } }) { return part.run?() ?? () }
        }
    }

    private func scrollList(_ rows: Int) {
        listFrom = max(0, listFrom + rows)
        lay(dialog != nil ? .dialog : .pop)
    }

    func nameVersion() {
        guard session.place == .open, let at = session.seen ?? session.current else { return }
        text.stringValue = session.versions[at].name
        dialog = .name(session.versions[at])
        updateNow()
        window.makeFirstResponder(text)
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.message = "Choose a save. It goes into slot \(session.number), and the save there now is kept."
        panel.beginSheetModal(for: window) { [weak self] in if $0 == .OK, let path = panel.url?.path { self?.session.open(file: path) } }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose the folder with user1.dat in it."
        panel.beginSheetModal(for: window) { [weak self] in if $0 == .OK, let path = panel.url?.path { self?.session.choose(folder: path) } }
    }

    func windowShouldClose(_ window: NSWindow) -> Bool {
        if editing != nil { commit() }
        guard !session.unsaved.isEmpty || session.isBusy else { return true }
        dialog = .closing
        updateNow()
        return false
    }

    func windowWillClose(_ note: Notification) {
        isClosed = true
        if !window.styleMask.contains(.fullScreen) { session.settings.frame = NSStringFromRect(window.frame) }
        NSApp.terminate(nil)
    }

    /// Closes only when every slot has been saved.
    func saveAndClose() {
        isClosing = true
        dialog = nil
        update()
    }

    private func goOnClosing() {
        guard !session.isBusy else { return }
        if session.isAsking || session.isWaiting || session.note?.isTrouble == true { isClosing = false; return }
        guard let next = session.unsaved.first else {
            isClosing = false
            return DispatchQueue.main.async { self.window.close() }
        }
        if next != session.number || session.place != .open { session.open(next) }
        if session.hasChanges { session.save() } else { isClosing = false }
    }
}

func chevron(_ middle: NSPoint, _ color: NSColor) {
    let path = NSBezierPath()
    path.move(to: NSPoint(x: middle.x - 4, y: middle.y - 2))
    path.line(to: NSPoint(x: middle.x, y: middle.y + 2))
    path.line(to: NSPoint(x: middle.x + 4, y: middle.y - 2))
    path.lineWidth = 1.5
    color.setStroke()
    path.stroke()
}

final class List: Panel {
    var scrolls: (Int) -> Void = { _ in }
    private var rest: CGFloat = 0
    override func scrollWheel(with event: NSEvent) {
        rest -= event.scrollingDeltaY / (event.hasPreciseScrollingDeltas ? 28 : 1)
        let rows = Int(rest)
        rest -= CGFloat(rows)
        if rows != 0 { scrolls(rows) }
    }
}

final class Field: NSTextField {
    private let hint: String

    init(_ hint: String) {
        self.hint = hint
        super.init(frame: .zero)
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        lineBreakMode = .byTruncatingTail
        cell?.isScrollable = true
        font = Type.plain.attributes(.black)[.font] as? NSFont
    }

    required init?(coder: NSCoder) { nil }

    /// VoiceOver sees the cell, not the field.
    var called = "" { didSet { cell?.setAccessibilityLabel(called) } }

    func dress(_ color: NSColor, _ hintColor: NSColor) {
        textColor = color
        placeholderAttributedString = NSAttributedString(string: hint, attributes: [.foregroundColor: hintColor, .font: font!])
    }
}

final class Window: NSWindow {
    var escape: () -> Void = {}, pressed: (NSView?) -> Void = { _ in }, keys: (NSEvent) -> Bool = { _ in false }

    override func performKeyEquivalent(with event: NSEvent) -> Bool { super.performKeyEquivalent(with: event) || keys(event) }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown { pressed(contentView?.hitTest(event.locationInWindow)) }
        super.sendEvent(event)
    }

    override func keyDown(with event: NSEvent) { if event.keyCode == 53 { escape() } else { super.keyDown(with: event) } }
    override func cancelOperation(_ sender: Any?) { escape() }
}

import AppKit
import Core
import Editor
import Files
import ImageIO

final class Remote {
    private let screen: Screen
    private var session: Session { screen.session }
    private var driver: Process?
    private(set) var isQuitting = false

    init(_ screen: Screen) { self.screen = screen }

    func answer(_ words: [String], _ done: @escaping (String, Bool) -> Void) {
        var words = words
        let asJson = words.last == "--json"
        if asJson { words.removeLast() }
        let rest = words.dropFirst().joined(separator: " ")
        func state() { settle { done(asJson ? self.json(all: rest == "all").written : self.text(), true) } }
        switch words.first {
        case "state": state()
        case "show-window":
            screen.window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            done("", true)
        case "press": press(rest) ? state() : done("There is nothing to press called \"\(rest)\". silksong state lists what is there.", false)
        case "click": click(words.dropFirst().compactMap { Double($0) }) ? state() : done("Say where, as in a screenshot: silksong click 300 200. Two more numbers drag to there.", false)
        case "hover": hover(rest) ? state() : done("There is nothing called \"\(rest)\".", false)
        case "type":
            type(rest)
            state()
        case "key": key(rest) ? state() : done("\"\(rest)\" isn’t a key. Like this: cmd+z, left, space, esc.", false)
        case "screenshot": settle { self.picture(rest) ? done(rest, true) : done("The picture couldn’t be written to \(rest).", false) }
        case "cua": cua(rest, done)
        case "quit":
            guard session.unsaved.isEmpty || rest == "anyway" else { return done("There are changes that aren’t saved. Save them, or use: silksong quit anyway", false) }
            isQuitting = true
            done("", true)
            DispatchQueue.main.async { NSApp.terminate(nil) }
        default: done("There is no command called \"\(words.first ?? "")\".", false)
        }
    }

    private func settle(_ then: @escaping () -> Void) {
        DispatchQueue.main.async { [self] in
            if session.isBusy { return DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { self.settle(then) } }
            screen.updateNow()
            then()
        }
    }

    private var panels: [Panel] {
        let floats = Screen.Level.allCases.reversed().compactMap { level in screen.floats[level].map { (level, $0) } }
        if let first = floats.first, first.0 == .dialog || first.0 == .full && floats.count == 1 { return [first.1] }
        return floats.map(\.1) + (session.place == .open ? [screen.bar] + (screen.pop == .overview ? [] : screen.heads) : [])
    }

    private var isCovered: Bool { screen.floats[.dialog] != nil || session.place != .open }

    private func text() -> String {
        var lines: [String] = []
        for panel in panels {
            lines.append(panel.parts.compactMap { part in
                part.isQuiet || part.called.isEmpty ? nil : part.run == nil ? part.called : "[\(part.isOn == true ? "x " : "")\(part.called)\(part.isEnabled ? "" : " (off)")]"
            }.joined(separator: "  "))
        }
        if session.hasChanges { lines.append("Changes: " + session.changes.map { "\(session.book.name($0)) \(session.book.words($0, session.draft!.value($0)))" }.joined(separator: ", ")) }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private func json(all: Bool) -> Json {
        func field(_ name: String, _ value: Json) -> Json.Field { Json.Field(name, value) }
        let book = session.book
        let controls = panels.flatMap { panel in panel.parts.filter { !$0.isQuiet && !$0.called.isEmpty }.map { (panel, $0) } }.map { panel, part -> Json in
            var fields = [field("name", .text(part.called)), field("kind", .text(part.run == nil ? "words" : "button")), field("at", middle(part.box, panel))]
            if let isOn = part.isOn { fields.append(field("on", .bool(isOn))) }
            if !part.isEnabled { fields.append(field("enabled", .bool(false))) }
            return .object(fields)
        }
        var fields = [
            field("slot", .int(session.number)), field("place", .text("\(session.place)")), field("complete", session.sheet.map { .int($0.completion) } ?? .atom("null")),
            field("versions", .int(session.versions.count)), field("position", .int(session.position)), field("inThePast", .bool(session.seen != nil)),
            field("changes", .list(session.changes.map { key in
                .object([field("name", .text(book.name(key))), field("was", .text(book.words(key, session.draft!.oldValue(key)))), field("now", .text(book.words(key, session.draft!.value(key))))])
            })),
            field("unsavedSlots", .list(session.unsaved.map { .int($0) })), field("message", session.note.map { .text($0.text) } ?? .atom("null")),
            field("find", .text(screen.find.stringValue)), field("pointedAt", (screen.editing ?? screen.pointed).map { .text(book.things[$0].name) } ?? .atom("null")),
            field("keyboardOn", .text(focus)), field("controls", .list(controls)),
        ]
        if all, let sheet = session.sheet {
            fields.append(field("things", .list(book.things.indices.map { i in
                let tile = session.tile(i, sheet)
                return .object([field("key", .text(book.things[i].key)), field("name", .text(book.things[i].name)), field("value", .int(sheet[i])),
                                field("words", .text(screen.says(i))), field("ring", .text("\(tile.ring)")), field("at", middle(screen.board.box(i), screen.board))])
            })))
        }
        return .object(fields)
    }

    private func middle(_ box: NSRect, _ view: NSView) -> Json {
        let place = view.convert(NSPoint(x: box.midX, y: box.midY), to: screen.root)
        return .list([.int(Int(place.x)), .int(Int(place.y))])
    }

    private var focus: String {
        let window = screen.window
        guard let view = window.firstResponder as? NSView else { return "nothing" }
        if screen.isInside(view, screen.find) { return "Find" }
        if screen.isInside(view, screen.number) { return "number" }
        if screen.isInside(view, screen.text) { return "text" }
        if view === screen.board { return "board: \(screen.says(screen.board.place))" }
        if view === screen.strip { return "versions" }
        return (view as? Panel)?.focused?.called ?? "nothing"
    }

    private func plain(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "×" || $0 == "−" || $0 == "+" } }

    private func press(_ name: String) -> Bool {
        let word = plain(name)
        guard !word.isEmpty else { return false }
        let parts = panels.flatMap(\.parts).filter { $0.run != nil && $0.isEnabled }
        if let part = parts.first(where: { plain($0.called) == word || plain($0.name) == word }) ?? parts.first(where: { plain($0.called).hasPrefix(word) }) {
            part.run?()
            return true
        }
        if !isCovered {
            if screen.pop != .overview, let i = tile(name) { screen.board.move(to: i); screen.press(i); return true }
            if let i = (0..<screen.strip.count).last(where: { plain(screen.strip.words($0)) == word || $0 < session.versions.count && !session.versions[$0].name.isEmpty && plain(session.versions[$0].name) == word }) {
                screen.look(i >= session.versions.count ? nil : i)
                return true
            }
        }
        for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] {
            menu.delegate?.menuNeedsUpdate?(menu)
            if let at = menu.items.firstIndex(where: { plain($0.title) == word && $0.isEnabled }) { menu.performActionForItem(at: at); return true }
        }
        return false
    }

    private func click(_ at: [Double]) -> Bool {
        guard at.count == 2 || at.count == 4 else { return false }
        let window = screen.window, height = screen.root.bounds.height
        func event(_ type: NSEvent.EventType, _ way: Double) -> NSEvent {
            let place = NSPoint(x: at[0] + (at[at.count - 2] - at[0]) * way, y: height - at[1] - (at[at.count - 1] - at[1]) * way)
            return NSEvent.mouseEvent(with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                      context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        let start = event(.leftMouseDown, 0), end = event(.leftMouseUp, 1)
        // A window that was never on the screen drops mouse events, so they also go to the view they would have reached.
        let view = window.isVisible ? nil : window.contentView?.superview?.hitTest(start.locationInWindow)
        // A text field waits for the end of the press before it returns.
        NSApp.postEvent(end, atStart: false)
        window.sendEvent(start)
        view?.mouseDown(with: start)
        for step in 1...30 where at.count == 4 {
            let move = event(.leftMouseDragged, Double(step) / 30)
            window.sendEvent(move)
            view?.mouseDragged(with: move)
        }
        if let end = NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .eventTracking, dequeue: true) {
            window.sendEvent(end)
            view?.mouseUp(with: end)
        }
        return true
    }

    private func tile(_ name: String) -> Int? {
        let book = session.book
        return book[name] ?? book.things.firstIndex { plain($0.name) == plain(name) }
    }

    private func hover(_ name: String) -> Bool {
        if case .section(let i)? = screen.pop, let group = session.book.sections[i].groups.firstIndex(where: { plain($0.name) == plain(name) }) { screen.hover(group); return true }
        if screen.pop == .overview, let i = session.book.sections.firstIndex(where: { plain($0.name) == plain(name) }) { screen.hover(i); return true }
        guard !isCovered, screen.pop != .overview, let i = tile(name) else { return false }
        screen.pointed = i
        return true
    }

    private func type(_ text: String) {
        if screen.window.firstResponder as? NSTextView == nil { screen.window.makeFirstResponder(screen.find) }
        (screen.window.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func key(_ words: String) -> Bool {
        let codes: [String: (UInt16, String)] = ["left": (123, "\u{F702}"), "right": (124, "\u{F703}"), "down": (125, "\u{F701}"), "up": (126, "\u{F700}"), "space": (49, " "), "return": (36, "\r"),
                                                 "enter": (36, "\r"), "esc": (53, "\u{1B}"), "escape": (53, "\u{1B}"), "tab": (48, "\t"), "delete": (51, "\u{7F}")]
        let parts = words.lowercased().split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        var flags: NSEvent.ModifierFlags = []
        for part in parts.dropLast() {
            guard let flag = ["cmd": NSEvent.ModifierFlags.command, "shift": .shift, "alt": .option, "ctrl": .control][part] else { return false }
            flags.insert(flag)
        }
        guard let last = parts.last, let (code, text) = codes[last] ?? (last.count == 1 ? (0, flags.contains(.shift) ? last.uppercased() : last) : nil) else { return false }
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: screen.window.windowNumber,
                                           context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) else { return false }
        if flags.contains(.command) { return screen.window.performKeyEquivalent(with: event) }
        screen.window.sendEvent(event)
        return true
    }

    private static func swap(_ old: AnyObject, for new: AnyObject, in layer: CALayer) {
        if let shown = layer.contents as AnyObject?, shown === old { layer.contents = new }
        layer.sublayers?.forEach { swap(old, for: new, in: $0) }
    }

    /// Works while the window is hidden or behind others.
    private func picture(_ path: String) -> Bool {
        guard let view = screen.window.contentView?.superview ?? screen.window.contentView, !path.isEmpty else { return false }
        screen.motion.finish()
        screen.strip.finish()
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        CATransaction.flush()
        let size = view.bounds.size
        guard let context = CGContext(data: nil, width: Int(size.width) * 2, height: Int(size.height) * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return false }
        context.scaleBy(x: 2, y: 2)
        // From the memory that the screen shows, macOS would copy the whole sheet for each picture on it. From an image, in this order of colours, it doesn't.
        if let layer = view.layer, let sheet = screen.pictures.sheet, let image = screen.pictures.image {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            Remote.swap(sheet, for: image, in: layer)
            layer.render(in: context)
            Remote.swap(image, for: sheet, in: layer)
            CATransaction.commit()
        }
        guard let image = context.makeImage(), let file = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(file, image, nil)
        return CGImageDestinationFinalize(file)
    }

    private func cua(_ word: String, _ done: @escaping (String, Bool) -> Void) {
        let path = data + "/cua"
        switch word {
        case "start":
            if driver?.isRunning == true { return done("cua-driver is running. Its socket is \(path)", true) }
            let places = ["/Applications/CuaDriver.app/Contents/MacOS/cua-driver", "/opt/homebrew/bin/cua-driver", "/usr/local/bin/cua-driver"]
            guard let program = places.first(where: { access($0, X_OK) == 0 }) else { return done("cua-driver isn’t installed on this Mac.", false) }
            let child = Process()
            child.executableURL = URL(fileURLWithPath: program)
            child.arguments = ["serve", "--embedded", "--no-overlay", "--socket", path]
            child.environment = ProcessInfo.processInfo.environment.merging(["CUA_DRIVER_EMBEDDED": "1", "CUA_DRIVER_HOST_BUNDLE_ID": Bundle.main.bundleIdentifier ?? ""]) { $1 }
            child.standardOutput = FileHandle.nullDevice
            child.standardError = FileHandle.nullDevice
            do { try child.run() } catch { return done("cua-driver didn’t start: \(error.localizedDescription)", false) }
            driver = child
            waitForDriver(path, 100, done)
        case "stop":
            stopDriver()
            done("cua-driver has stopped.", true)
        default: done("Use: silksong cua start, or silksong cua stop", false)
        }
    }

    private func waitForDriver(_ path: String, _ tries: Int, _ done: @escaping (String, Bool) -> Void) {
        if access(path, F_OK) == 0 { return done("cua-driver runs as part of this app. Use it with: cua-driver call list_apps --socket \"\(path)\"", true) }
        guard tries > 0, driver?.isRunning == true else {
            stopDriver()
            return done("cua-driver didn’t start.", false)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.waitForDriver(path, tries - 1, done) }
    }

    func stopDriver() {
        driver?.terminate()
        driver = nil
        unlink(data + "/cua")
    }
}

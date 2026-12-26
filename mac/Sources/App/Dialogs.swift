import AppKit
import Editor
import Files

extension Screen {
    static let keys = [("Move on the board", "arrows"), ("Give or take", "space"), ("Give what you sweep over", "drag"), ("Save", "⌘S"), ("Undo", "⌘Z"), ("Redo", "⇧⌘Z"),
                       ("Find", "⌘F"), ("Slots 1 to 4", "⌘1 to ⌘4"), ("How far this save is", "⌘I"), ("Earlier version", "⌘["), ("Later version", "⌘]"), ("Back to now", "esc"), ("Settings", "⌘,"), ("Open a file", "⌘O")]

    func content(_ dialog: Dialog) -> Content {
        let width: CGFloat = 620, session = session
        var stack = Stack(width, padding: 24)
        let shut: () -> Void = { [weak self] in self?.dialog = nil; self?.update() }
        func title(_ words: String) {
            stack.parts.append(.words(words, NSRect(x: 24, y: 16, width: 500, height: 32), Type(size: 21)))
            stack.parts.append(.quiet("×", NSRect(x: width - 48, y: 16, width: 32, height: 32), Type(size: 18, align: .center), theme.second, spoken: "Close", shut))
            stack.y = 60
        }
        func line(_ y: CGFloat) { stack.parts.append(Part(box: NSRect(x: 24, y: y, width: width - 48, height: 1), name: "", look: .drawn { box, _ in theme.line.setFill(); box.fill() })) }
        func foot(_ name: String, enabled: Bool = true, _ run: @escaping () -> Void) {
            stack.y += 16
            let wide = Type.strong.measure(name).width + 30
            stack.parts.append(.button("Cancel", NSRect(x: width - 24 - wide - 8 - 80, y: stack.y, width: 80, height: 32), shut))
            stack.parts.append(.button(name, NSRect(x: width - 24 - wide, y: stack.y, width: wide, height: 32), main: true, enabled: enabled, run))
            stack.y += 32
        }

        switch dialog {
        case .settings:
            title("Settings")
            func row(_ name: String, _ more: String, _ wide: CGFloat, _ make: (NSRect) -> [Part]) {
                if stack.y > 60 { line(stack.y) }
                let room = width - 48 - wide - 16
                stack.parts.append(.words(name, NSRect(x: 24, y: stack.y + (more.isEmpty ? 0 : 10), width: room, height: more.isEmpty ? 56 : 18)))
                if !more.isEmpty { stack.parts.append(.words(more, NSRect(x: 24, y: stack.y + 29, width: room, height: 16), Type(size: 12), theme.second)) }
                stack.parts += make(NSRect(x: width - 24 - wide, y: stack.y + 12, width: wide, height: 32))
                stack.y += 56
            }
            func toggle(_ name: String, _ key: WritableKeyPath<Settings, Bool>) -> (NSRect) -> [Part] {
                { [Part(box: NSRect(x: $0.maxX - 40, y: $0.minY + 4, width: 40, height: 24), name: "", look: .toggle, spoken: name, isOn: session.settings[keyPath: key], run: { session.settings[keyPath: key].toggle() })] }
            }
            func choice<T: Equatable>(_ all: [(String, T)], _ now: T, _ set: @escaping (T) -> Void) -> (NSRect) -> [Part] {
                { box in
                    let wide = (box.width - 6 * CGFloat(all.count - 1)) / CGFloat(all.count)
                    return all.enumerated().map { i, one in
                        var part = Part.button(one.0, NSRect(x: box.minX + CGFloat(i) * (wide + 6), y: box.minY, width: wide, height: 32)) { set(one.1) }
                        part.isOn = one.1 == now
                        return part
                    }
                }
            }
            let folder = session.saves?.folder.replacingOccurrences(of: Saves.home, with: "~") ?? "Not found"
            row("Saves", folder, 90) { [.button("Choose", $0, spoken: "Choose the folder with the saves") { [weak self] in self?.dialog = nil; self?.update(); self?.chooseFolder() }] }
            row("Versions to keep", "", 384, choice(Settings.Keep.allCases.map { ($0.rawValue, $0) }, session.settings.keep) { session.settings.keep = $0 })
            row("Bring in the copies Silksong keeps", "", 40, toggle("Bring in the copies Silksong keeps", \.bringIn))
            row("If Silksong is open when you save", "", 250, choice([("Ask me", true), ("Wait until it quits", false)], session.settings.asks) { session.settings.asks = $0 })
            row("Allow numbers above the game’s limit", "Silksong loads them, but may cut them down later", 40, toggle("Allow numbers above the game’s limit", \.over))
            row("Appearance", "", 384, choice(Settings.Look.allCases.map { ($0.rawValue, $0) }, session.settings.look) { [weak self] in session.settings.look = $0; self?.root.themeChanged() })
        case .keyboard:
            title("Keyboard")
            for (i, key) in Screen.keys.enumerated() {
                let x: CGFloat = i % 2 == 0 ? 24 : 326, y = stack.y + CGFloat(i / 2) * 34
                stack.parts.append(.words(key.0, NSRect(x: x, y: y, width: 190, height: 34)))
                stack.parts.append(.words(key.1, NSRect(x: x + 170, y: y, width: 100, height: 34), Type(align: .right), theme.second))
            }
            stack.y += CGFloat((Screen.keys.count + 1) / 2) * 34
        case .about:
            title("Silksong save editor")
            stack.text("Changes a Hollow Knight: Silksong save, and keeps every version of it. Base game only.\n\nNot made by Team Cherry. Silksong and its pictures belong to Team Cherry.")
        case .name(let version):
            title("Name this version")
            stack.text("\(Moment(version.time).words). \(version.about).", .plain, theme.second)
            stack.y = 92
            stack.parts.append(Part(box: NSRect(x: 24, y: 92, width: width - 48, height: 32), name: "", look: .drawn { box, _ in outline(box, 8, theme.edge) }))
            stack.y = 124
            foot("Save the name") { [weak self] in
                guard let self else { return }
                let name = text.stringValue
                self.dialog = nil
                session.rename(version, name)
            }
        case .copy:
            title("Copy to another slot")
            let slots = session.slots().filter { $0.number != session.number }
            stack.text(session.seenVersion.map { "Copies the version from \(Moment($0.time).inside)." } ?? "Copies slot \(session.number) as it is saved now.", .plain, theme.second)
            stack.y += 8
            for info in slots {
                let words = info.isEmpty ? "Empty" : "Its save becomes an older version", box = NSRect(x: 16, y: stack.y, width: width - 32, height: 40)
                stack.parts.append(Part(box: box, name: "", look: .row, spoken: "Slot \(info.number), \(words)", isOn: chosen == info.number, run: { [weak self] in self?.chosen = info.number; self?.update() }))
                stack.parts.append(Part(box: box.insetBy(dx: 10, dy: 0), name: "Slot \(info.number)", look: .words(.plain, theme.text), isQuiet: true))
                stack.parts.append(Part(box: box.insetBy(dx: 10, dy: 0), name: words, look: .words(Type(align: .right), theme.second), isQuiet: true))
                stack.y += 40
            }
            foot("Copy here", enabled: chosen != nil) { [weak self] in
                guard let self, let to = chosen else { return }
                self.dialog = nil
                session.copy(to: to)
            }
        case .commandLine:
            title("Command line")
            let path = Bundle.main.executablePath ?? "silksong", alias = "alias silksong=\"\(path)\""
            stack.text("Everything here also works in Terminal, and for agents. Paste this line there first:", .plain, theme.second)
            stack.y += 8
            // The smallest window has room for all of it in smaller letters.
            let help = Commands.help.split(separator: "\n", omittingEmptySubsequences: false), room = root.bounds.height - 190, isSmall = CGFloat(help.count) * 15 > room
            let mono = NSFont.monospacedSystemFont(ofSize: isSmall ? 11 : 12, weight: .regular), high: CGFloat = isSmall ? 14 : 15
            func code(_ words: String, _ box: NSRect) {
                stack.parts.append(Part(box: box, name: "", look: .drawn { box, _ in
                    (words as NSString).draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [.font: mono, .foregroundColor: theme.text])
                }, spoken: words))
            }
            code(alias, NSRect(x: 24, y: stack.y + 8, width: width - 48 - 90, height: 18))
            stack.parts.append(.button("Copy", NSRect(x: width - 24 - 76, y: stack.y, width: 76, height: 32), spoken: "Copy the line") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(alias, forType: .string)
            })
            stack.y += 44
            line(stack.y)
            let rows = min(help.count, Int(room / high))
            listFrom = min(listFrom, max(0, help.count - rows))
            code(help.dropFirst(listFrom).prefix(rows).joined(separator: "\n"), NSRect(x: 24, y: stack.y + 12, width: width - 40, height: CGFloat(rows) * high))
            stack.y += 12 + CGFloat(rows) * high
        case .closing:
            let slots = session.unsaved, isOne = slots.count == 1
            title(isOne ? "Slot \(slots[0]) has changes that aren’t saved" : "Slots \(slots.dropLast().map(String.init).joined(separator: ", ")) and \(slots.last ?? 0) have changes that aren’t saved")
            stack.text(session.isWaiting ? "They wait for Silksong to quit. They are gone when you close the window before that." : "They are gone when you close without saving.", .plain, theme.second)
            stack.y += 16
            var x = width - 24
            for (name, isMain, run) in [("Save and close", true, { [weak self] in self?.saveAndClose() }), ("Close without saving", false, { [weak self] in self?.window.close() }),
                                        ("Keep editing", false, shut)] as [(String, Bool, () -> Void)] {
                let wide = Type.strong.measure(name).width + 30
                x -= wide
                stack.parts.append(.button(name, NSRect(x: x, y: stack.y, width: wide, height: 32), main: isMain, run))
                x -= 8
            }
            stack.y += 32
        }
        let height = stack.y + 24
        return (stack.parts, NSRect(x: (root.bounds.width - width) / 2, y: max(20, (root.bounds.height - height) / 2 - 20), width: width, height: height), dialog == .commandLine ? .list : .panel)
    }
}

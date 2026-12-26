import AppKit
import Editor
import Files

private var shared: App?

func run(folder: String?, isHidden: Bool) {
    guard let book = readBook(resources() + "/things") else { fail("The app is damaged: Resources/things is missing.") }
    let pictures = Pictures(resources()), app = NSApplication.shared
    app.setActivationPolicy(isHidden ? .prohibited : .regular)
    shared = App(Session(book, data: data, folder: folder), pictures, isHidden: isHidden)
    app.delegate = shared
    app.run()
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let session: Session, screen: Screen, remote: Remote
    private let isHidden: Bool
    private var game: DispatchSourceProcess?
    private let work = DispatchQueue(label: "saving", qos: .userInitiated)

    init(_ session: Session, _ pictures: Pictures, isHidden: Bool) {
        self.session = session
        self.isHidden = isHidden
        session.away = { [work] job in work.async(execute: job) }
        session.back = { job in DispatchQueue.main.async(execute: job) }
        session.after = { seconds, job in DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: job) }
        screen = Screen(session, pictures, isHidden: isHidden)
        remote = Remote(screen)
        super.init()
        screen.window.pressed = { [screen] in screen.pressedOutside($0) }
        screen.window.keys = { [weak self] in self?.press($0) ?? false }
        session.whenGameQuits = { [weak self] in self?.wait(for: $0) }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        session.start()
        screen.updateNow()
        screen.window.makeFirstResponder(session.place == .open ? screen.board : screen.floats[.full])
        if !Socket.serve(in: data, { [self] words, done in giveMenu(); remote.answer(words, done) }) { NSApp.terminate(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.giveMenu() }
        // Reading a save and its versions leaves several MB behind that nothing uses.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { malloc_zone_pressure_relief(nil, 0) }
        if isHidden { return }
        screen.window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        remote.isQuitting || screen.isClosed || screen.windowShouldClose(screen.window) ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ note: Notification) {
        // A save that has begun is finished first.
        work.sync {}
        remote.stopDriver()
        Socket.stop(in: data)
    }

    func application(_ app: NSApplication, open urls: [URL]) { urls.first.map { session.open(file: $0.path) } }

    private func wait(for quit: @escaping () -> Void) {
        guard let pid = Game.running() else { return DispatchQueue.main.async(execute: quit) }
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        source.setEventHandler { [weak self] in
            self?.game = nil
            quit()
        }
        source.resume()
        game = source
        // It may have quit before the source was ready.
        if kill(pid, 0) != 0 { game = nil; DispatchQueue.main.async(execute: quit) }
    }

    private static let menus = ["Silksong Save Editor", "File", "Edit", "View", "Help"]
    private var jobs: [ObjectIdentifier: () -> Void] = [:]

    /// A menu that is there while the app starts gets more items from macOS, which load a lot of code.
    private func giveMenu() { if NSApp.mainMenu == nil { NSApp.mainMenu = menu() } }

    private func menu() -> NSMenu {
        let all = NSMenu()
        for name in App.menus {
            let menu = NSMenu(title: name), item = NSMenuItem()
            menu.delegate = self
            menu.autoenablesItems = false
            item.submenu = menu
            all.addItem(item)
            fill(menu)
        }
        return all
    }

    func menuNeedsUpdate(_ menu: NSMenu) { fill(menu) }

    private func fill(_ menu: NSMenu) {
        for item in menu.items { jobs[ObjectIdentifier(item)] = nil }
        menu.removeAllItems()
        for entry in entries(menu.title) {
            guard let entry else { menu.addItem(.separator()); continue }
            let item = NSMenuItem(title: entry.name, action: #selector(pick), keyEquivalent: entry.keys)
            item.target = self
            item.isEnabled = entry.isOn
            item.state = entry.isChosen ? .on : .off
            jobs[ObjectIdentifier(item)] = entry.run
            menu.addItem(item)
        }
        if menu.title == "Edit" {
            menu.addItem(.separator())
            // Text fields handle these themselves.
            for (name, action, key) in App.textKeys { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
        }
    }

    private static let textKeys = [("Cut", #selector(NSText.cut), "x"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste), "v"),
                                   ("Select All", #selector(NSText.selectAll), "a")]

    /// The menus have these keys too. But on a busy Mac, in one start of a hundred, macOS never answers a key of a menu.
    private func press(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control]), hasShift = flags.contains(.shift)
        guard flags.subtracting(.shift) == .command, let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        for name in App.menus {
            guard let entry = entries(name).compactMap({ $0 }).first(where: { $0.isOn && $0.keys.lowercased() == key && ($0.keys != key) == hasShift }) else { continue }
            entry.run()
            return true
        }
        guard !hasShift, let action = App.textKeys.first(where: { $0.2 == key })?.1 else { return false }
        return screen.window.firstResponder?.tryToPerform(action, with: nil) ?? false
    }

    @objc private func pick(_ item: NSMenuItem) { jobs[ObjectIdentifier(item)]?() }

    /// `keys` is pressed with ⌘, and a capital letter with ⇧⌘.
    struct Entry { let name: String, keys: String; var isOn = true, isChosen = false; let run: () -> Void }

    func entries(_ menu: String) -> [Entry?] {
        let session = session, screen = screen, isOpen = session.place == .open, hasSlot = isOpen || session.place == .empty || session.place == .damaged
        func dialog(_ new: Screen.Dialog) -> () -> Void { { screen.shutEditor(); screen.dialog = new; screen.update() } }
        switch menu {
        case "File":
            return (1...4).map { n in Entry(name: "Slot \(n)", keys: "\(n)", isOn: session.saves != nil, isChosen: n == session.number && session.place != .choosing) { screen.go(to: n) } }
                + [nil, Entry(name: "Open a File…", keys: "o", isOn: hasSlot, run: screen.chooseFile),
                   Entry(name: "Save", keys: "s", isOn: session.hasChanges && !session.isBusy) { screen.commit(); session.save() },
                   nil, Entry(name: "Name This Version…", keys: "", isOn: isOpen, run: screen.nameVersion),
                   Entry(name: "Copy to Another Slot…", keys: "", isOn: isOpen, run: dialog(.copy)),
                   Entry(name: "Show in Finder", keys: "", isOn: hasSlot) { _ = session.saves.map { NSWorkspace.shared.selectFile($0.slot(session.number).path, inFileViewerRootedAtPath: $0.folder) } },
                   nil, Entry(name: "Command Line…", keys: "", run: dialog(.commandLine)), nil,
                   Entry(name: "Close", keys: "w") { screen.window.performClose(nil) }]
        case "Edit":
            return [Entry(name: session.undoName, keys: "z", isOn: session.canUndo && session.seen == nil, run: session.undo),
                    Entry(name: "Redo", keys: "Z", isOn: session.canRedo && session.seen == nil, run: session.redo),
                    Entry(name: "Drop All Changes", keys: "", isOn: session.hasChanges, run: session.dropChanges), nil,
                    Entry(name: "Find", keys: "f", isOn: isOpen) { screen.window.makeFirstResponder(screen.find); screen.find.selectText(nil) }]
        case "View":
            let settings = session.settings
            return [Entry(name: "Normal Pictures", keys: "", isChosen: !settings.larger) { session.settings.larger = false },
                    Entry(name: "Larger Pictures", keys: "", isChosen: settings.larger) { session.settings.larger = true }, nil,
                    Entry(name: "How Far This Save Is", keys: "i", isOn: isOpen, isChosen: screen.pop == .overview) { screen.toggle(.overview) },
                    Entry(name: "Every Other Value", keys: "", isOn: isOpen, isChosen: screen.pop == .values) {
                        if screen.pop != .values { screen.search("") }
                        screen.toggle(.values)
                    }, nil,
                    Entry(name: "Earlier Version", keys: "[", isOn: isOpen) { screen.look(session.position - 1) },
                    Entry(name: "Later Version", keys: "]", isOn: session.seen != nil) { screen.look(session.position + 1) },
                    Entry(name: "Now", keys: "", isOn: session.seen != nil) { session.look(nil) }]
        case "Help":
            return [Entry(name: "Keyboard", keys: "", run: dialog(.keyboard)), Entry(name: "Command Line", keys: "", run: dialog(.commandLine))]
        default:
            return [Entry(name: "About Silksong Save Editor", keys: "", run: dialog(.about)), Entry(name: "Settings…", keys: ",", run: dialog(.settings)), nil,
                    Entry(name: "Hide", keys: "h") { NSApp.hide(nil) }, Entry(name: "Quit", keys: "q") { NSApp.terminate(nil) }]
        }
    }
}

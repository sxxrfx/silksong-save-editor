import Core
import Darwin
import Files

public final class Session {
    public enum Place: Equatable { case choosing, noSaves, empty, damaged, open }

    public struct Note {
        public let text: String
        public var isTrouble = false
        public var buttons: [(name: String, run: () -> Void)] = []
        /// Only when something was saved: what happened, what became of the old save, and the things in it.
        public private(set) var done: (big: String, kept: String, things: [Int])?

        public init(text: String, isTrouble: Bool = false, buttons: [(name: String, run: () -> Void)] = []) {
            self.text = text
            self.isTrouble = isTrouble
            self.buttons = buttons
        }

        init(done: String, kept: String, things: [Int], buttons: [(name: String, run: () -> Void)]) {
            self.init(text: done + "." + (kept.isEmpty ? "" : " " + kept), buttons: buttons)
            self.done = (done, kept, things)
        }
    }

    public struct SlotInfo {
        public let number: Int, time: Double
        public let sheet: Sheet?
        public let isEmpty: Bool
    }

    public let book: Book, data: String
    public var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            if remembers { settings.write(data + "/settings") }
            changed()
        }
    }
    /// Off for the command line, which shares the settings but never changes them.
    var remembers = true
    private var folder: String?
    public private(set) var saves: Saves?
    public private(set) var number = 1
    public private(set) var place = Place.choosing
    public private(set) var draft: Draft?
    public private(set) var versions: [Version] = []
    public private(set) var seen: Int?
    public var note: Note? { didSet { changed() } }
    public private(set) var isAsking = false
    public private(set) var isWaiting = false
    public private(set) var isBusy = false
    /// How often something was saved since the start.
    public private(set) var saved = 0
    private var drafts: [Int: Draft] = [:]
    private var file: [UInt8]?
    private var print = ""
    private var pending: Job?
    /// What the user asked for while a save was on its way. Until it is through, its slot stays on the board.
    private var later: [() -> Void] = []
    private var undoSave: (() -> Void)?
    private var tries = 0
    private var watch: Watch?
    private var sheets: [String: Sheet] = [:]

    public var changed: () -> Void = {}
    /// The app does slow work on another thread. The command line does everything in order.
    public var away: (@escaping () -> Void) -> Void = { $0() }
    public var back: (@escaping () -> Void) -> Void = { $0() }
    /// Only the app stays long enough to do something later.
    public var after: ((Double, @escaping () -> Void) -> Void)?
    public var time = Time()
    public var savesAnyway = false
    public var gameRuns: () -> Bool = { Game.running() != nil }
    public var whenGameQuits: (@escaping () -> Void) -> Void = { _ in }

    public init(_ book: Book, data: String, folder: String? = nil) {
        self.book = book
        self.data = data
        self.folder = folder
        settings = Settings(data + "/settings")
        saves = Saves(folder ?? settings.folder, data: data)
    }

    public func start() {
        saves = Saves(folder ?? settings.folder, data: data)
        guard let saves else { return show(.noSaves) }
        let used = (1...4).filter { access(saves.slot($0).path, F_OK) == 0 }
        if let slot = settings.slot ?? (used.count == 1 ? used[0] : nil) { return open(slot) }
        show(used.isEmpty ? .noSaves : .choosing)
    }

    private func waits(_ job: @escaping (Session) -> Void) -> Bool {
        if isBusy { later.append { [weak self] in self.map(job) } }
        return isBusy
    }

    public func choose() { if !waits({ $0.choose() }) { show(.choosing) } }

    public func choose(folder: String) {
        if waits({ $0.choose(folder: folder) }) { return }
        guard let found = Saves(folder, data: data), (1...4).contains(where: { access(found.slot($0).path, F_OK) == 0 }) else {
            note = Note(text: "There are no Silksong saves in that folder.", isTrouble: true)
            return
        }
        if let slot = unsaved.first {
            note = Note(text: "Slot \(slot) has changes that aren’t saved. Save or drop them first, then choose another folder.", isTrouble: true)
            return
        }
        self.folder = nil
        settings.folder = folder
        settings.slot = nil
        start()
    }

    private func show(_ place: Place) {
        keepDraft()
        watch = nil
        self.place = place
        note = nil
    }

    private func keepDraft() {
        putAway()
        seen = nil
        stopWaiting()
        undoSave = nil
    }

    private func putAway() {
        if hasChanges { drafts[number] = draft }
        draft = nil
    }

    private var slot: Slot { saves!.slot(number) }
    private var store: Versions { saves!.versions(number) }

    public func open(_ number: Int) {
        guard let saves, (1...4).contains(number), !waits({ $0.open(number) }) else { return }
        keepDraft()
        self.number = number
        settings.slot = number
        note = nil
        sheets = [:]
        let slot = saves.slot(number), store = store
        try? slot.mend(store)
        file = nil
        print = ""
        read()
        versions = store.all()
        watch = after == nil ? nil : Watch(slot) { [weak self] in self?.fileChanged() }
        let bytes = file, brings = settings.bringIn, keep = settings.keep, current = print
        away { [weak self] in
            if let bytes { _ = try? store.keep(bytes, .game, time: written(slot.path) ?? now()) }
            if brings { saves.bringIn(number) }
            store.trim(keeping: keep == .hundred ? 100 : nil, days: keep == .month ? 30 : nil, current: current)
            self?.back { if self?.number == number { self?.listVersions() } }
        }
        changed()
    }

    private func listVersions() {
        let looking = seen.map { versions[$0] }
        versions = store.all()
        seen = looking.flatMap { old in versions.firstIndex { $0.time == old.time && $0.print == old.print } }
        changed()
    }

    private func read() {
        do {
            guard let bytes = try slot.read() else {
                place = .empty
                (file, print) = (nil, "")
                putAway()
                return
            }
            file = bytes
            print = fingerprint(bytes)
            let save = try Save(file: bytes, aes)
            if draft == nil { draft = drafts.removeValue(forKey: number) }
            if draft == nil { draft = Draft(save, book) } else { draft!.move(onto: save) }
            place = .open
        } catch {
            place = .damaged
            why = reason(error)
            putAway()
        }
    }

    public private(set) var why = ""

    public var lastGood: Version? { versions.last { $0.print != print && $0.kind != .notUsed && sheet($0) != nil } }

    public func fileChanged() {
        guard !isBusy, let saves else { return }
        let bytes = try? saves.slot(number).read()
        if let bytes, fingerprint(bytes) == print, place != .empty { tries = 0; return }
        if bytes == nil, place == .empty { return }
        if bytes.flatMap({ try? Save(file: $0, aes) }) == nil, tries < 40, let after {
            // The game may be in the middle of it.
            tries += 1
            return after(0.25) { [weak self] in self?.fileChanged() }
        }
        tries = 0
        let count = draft?.changes.count ?? 0
        if let bytes { _ = try? store.keep(bytes, .game, time: written(slot.path) ?? now()) }
        read()
        undoSave = nil
        note = nil
        listVersions()
        let left = draft?.changes.count ?? 0
        if isWaiting, case .changes? = pending, left == 0 { stopWaiting() }
        if isWaiting { return waitForGame() }
        guard count > 0, place == .open else { return }
        note = Note(text: "Silksong saved slot \(number) while you were editing. "
            + (left == 0 ? "It already has your changes." : "Your \(Editor.count(left, "change")) now \(left == 1 ? "sits" : "sit") on top of its new save."))
    }

    public var changes: [Key] { draft?.changes ?? [] }
    public var hasChanges: Bool { !changes.isEmpty }
    public var unsaved: [Int] { (drafts.keys + (hasChanges ? [number] : [])).sorted() }

    public var seenVersion: Version? { seen.map { versions[$0] } }
    public var sheet: Sheet? { seenVersion.flatMap(sheet) ?? draft?.sheet }
    public var current: Int? { versions.lastIndex { $0.print == print } }

    public func sheet(_ version: Version) -> Sheet? {
        if let known = sheets[version.print] { return known }
        guard let save = try? Save(file: store.read(version), aes) else { return nil }
        let sheet = Sheet(save.player, book)
        if sheets.count > 200 { sheets = [:] }
        sheets[version.print] = sheet
        return sheet
    }

    public func title(_ version: Version) -> String { version.title(store.note(version)) }

    public func slots() -> [SlotInfo] {
        guard let saves else { return [] }
        return (1...4).map { number in
            let path = saves.slot(number).path, time = written(path)
            let save = (try? readFile(path)).flatMap { try? Save(file: $0, aes) }
            return SlotInfo(number: number, time: time ?? 0, sheet: save.map { Sheet($0.player, book) }, isEmpty: time == nil)
        }
    }

    public func look(_ index: Int?) {
        guard place == .open else { return }
        var index = index.map { max(0, $0) }
        if let i = index, i >= versions.count || i == current && !hasChanges { index = nil }
        guard index != seen else { return }
        if let i = index, sheet(versions[i]) == nil {
            note = Note(text: "The version from \(Moment(versions[i].time).inside) can’t be read. Its file is kept.", isTrouble: true)
            return
        }
        seen = index
        note = nil
    }

    public var position: Int { seen ?? (hasChanges ? versions.count : current ?? max(0, versions.count - 1)) }

    public func step(_ by: Int) { look(position + by) }

    @discardableResult
    public func apply(_ edits: [(key: Key, value: Value)], _ label: String) -> Bool {
        guard draft != nil, place == .open else { return false }
        let edits = settings.over ? edits : edits.map { edit in
            guard case .thing(let i) = edit.key, let most = book.limit(i, in: draft!.now) else { return edit }
            return (edit.key, .number(min(edit.value.number, max(most, draft!.sheet[i]))))
        }
        guard draft!.apply(edits, label) else { return false }
        changesAreNew()
        return true
    }

    private func changesAreNew() {
        note = nil
        guard isWaiting else { return }
        if hasChanges, case .changes? = pending { waitForGame() } else { stopWaiting() }
    }

    public func set(_ i: Int, _ value: Int) { apply([(.thing(i), .number(value))], book.things[i].name) }

    /// What was typed. A number that doesn't fit is told in words, and never quietly made to fit.
    public func set(_ i: Int, typed: String) {
        let thing = book.things[i], range = thing.range
        guard let old = draft?.sheet[i], !typed.isEmpty else { return }
        guard let number = Book.number(typed) else {
            note = Note(text: "“\(typed)” doesn’t fit \(thing.name), so it stays \(grouped(old)).", isTrouble: true)
            return
        }
        set(i, min(max(number, range.lowerBound), range.upperBound))
        guard let new = draft?.sheet[i], new != number else { return }
        let why = range.contains(number) ? "The game carries \(grouped(book.limit(i, in: draft!.now) ?? new)) at most" : "\(thing.name) goes from \(range.lowerBound) to \(grouped(range.upperBound))"
        note = Note(text: "\(why), so \(grouped(number)) became \(grouped(new)).", isTrouble: true)
    }

    public func give(_ things: some Sequence<Int>, _ label: String) {
        if let draft { apply(draft.missing(in: things), label) }
    }

    public func take(_ things: some Sequence<Int>, _ label: String) {
        apply(things.filter { book.things[$0].isSwitch }.map { (.thing($0), .number(0)) }, label)
    }

    public func bringBack(_ i: Int) {
        guard let old = sheet, let draft, seen != nil else { return }
        let slots = book.slots(of: i).indices.flatMap { [Key.slot(crest: i, $0), .open(crest: i, $0)] }.filter { old.slots[$0] != nil }
        let keys = [.thing(i)] + slots, name = book.things[i].name
        let isBack = keys.allSatisfy { draft.sheet[$0] == old[$0] }
        if isBack, keys.contains(where: { draft.was[$0] != old[$0] }) {
            // A tool that comes back also leaves its slot, so the step itself has to go.
            self.draft!.forget(keys)
            apply(keys.map { ($0, draft.was[$0]) }, name)
            changesAreNew()
            note = Note(text: "\(name) stays as it is now.")
        } else if apply(keys.map { ($0, old[$0]) }, name) {
            note = Note(text: "\(name) comes back as it was then. The rest stays as it is now.")
        }
    }

    public var canUndo: Bool { draft?.steps.isEmpty == false || undoSave != nil }
    public var canRedo: Bool { draft?.undone.isEmpty == false }
    public var undoName: String { draft?.steps.last.map { "Undo \($0.label)" } ?? (undoSave != nil ? "Undo the last save" : "Undo") }

    public func undo() {
        if draft?.undo() != nil { changesAreNew() } else if let undoSave { undoSave() }
    }

    public func redo() { if draft?.redo() != nil { changesAreNew() } }

    public func dropChanges() {
        draft?.dropAll()
        changesAreNew()
    }

    private enum Job {
        /// The changes on the board, on top of what is in the slot when it is written.
        case changes
        case whole([UInt8], Version.Kind, note: String, done: String, kept: String, restores: Draft? = nil)
    }

    public func save() { if hasChanges { put(.changes) } }

    public func goBack(_ index: Int? = nil) {
        guard let index = index ?? seen, versions.indices.contains(index) else { return }
        let version = versions[index], left = changes.count
        guard sheet(version) != nil, let bytes = try? store.read(version) else {
            note = Note(text: "That version can’t be read, so slot \(number) stays as it is.", isTrouble: true)
            return
        }
        put(.whole(wrapped(bytes), .wentBack, note: "", done: "Slot \(number) is back to \(Moment(version.time).inside)", kept: "The version you left is kept"
            + (left > 0 ? ", and Undo brings back your \(Editor.count(left, "change"))." : ".")))
    }

    public func open(file path: String) {
        if waits({ $0.open(file: path) }) { return }
        let name = path.split(separator: "/").last.map(String.init) ?? path
        guard place != .choosing, place != .noSaves else {
            note = Note(text: "\(name) needs a slot. Choose \(place == .choosing ? "one" : "the folder with your saves") first.", isTrouble: true)
            return
        }
        do {
            var bytes = try readFile(path)
            if (try? Save(file: bytes, aes)) == nil, let inside = Saves.insideRestorePoint(bytes) { bytes = inside }
            _ = try Save(file: bytes, aes)
            put(.whole(wrapped(bytes), .file, note: name, done: "\(name) is now the save in slot \(number)", kept: file == nil ? "" : "The one before it is kept."))
        } catch {
            note = Note(text: "\(name) can’t be opened, because \(reason(error)).", isTrouble: true)
        }
    }

    public func copy(to other: Int) {
        if waits({ $0.copy(to: other) }) { return }
        guard other != number, let bytes = seenVersion.map({ try? store.read($0) }) ?? file else { return }
        guard (try? Save(file: bytes, aes)) != nil else {
            note = Note(text: "Slot \(number) can’t be read, so it wasn’t copied.", isTrouble: true)
            return
        }
        let from = number
        open(other)
        put(.whole(wrapped(bytes), .file, note: "Copied from slot \(from)", done: "Slot \(from) was copied here, to slot \(other)", kept: file == nil ? "" : "The save before it is kept."))
    }

    private func wrapped(_ bytes: [UInt8]) -> [UInt8] {
        guard let (text, wrapped) = try? Container.open(bytes, aes), !wrapped else { return bytes }
        return Container.close(text, wrapped: true, aes)
    }

    public func rename(_ version: Version, _ name: String) {
        do { try store.rename(version, to: name) } catch {
            note = Note(text: "The name wasn’t saved, because \(reason(error)).", isTrouble: true)
        }
        listVersions()
    }

    private func put(_ job: Job, anyway: Bool = false) {
        guard !isBusy else { return }
        if !anyway, !savesAnyway, gameRuns() {
            pending = job
            whenGameQuits { [weak self] in self?.gameHasQuit() }
            isAsking = settings.asks
            if isAsking { changed() } else { waitForGame() }
            return
        }
        stopWaiting()
        let bytes: [UInt8], kind: Version.Kind, words: String, done: String, kept: String, restores: Draft?, keepsChanges: Bool, things: [Int]
        switch job {
        case .changes:
            guard let draft, hasChanges else { return changed() }
            (bytes, kind, words) = (Container.close(draft.text, wrapped: draft.base.wrapped, aes), .edited, book.summary(changes))
            (done, restores, keepsChanges) = ("\(Editor.count(changes.count, "change")) saved to slot \(number)", nil, true)
            kept = "Your old save\(current.map { " from \(Moment(versions[$0].time).inside)," } ?? "") is kept."
            things = changes.compactMap { if case .thing(let i) = $0 { i } else { nil } }
        case .whole(let file, let what, let note, let text, let old, let draft):
            (bytes, kind, words, done, kept, restores, keepsChanges, things) = (file, what, note, text, old, draft, false, [])
        }
        var slot = slot
        if !gameRuns() { slot.rest = 0 }
        slot.time = time
        let store = store, before = file, old = draft, number = number
        isBusy = true
        away { [weak self, slot] in
            let result = Result { try slot.put(bytes, over: before, kind, note: words, store) }
            self?.back {
                guard let self else { return }
                self.isBusy = false
                let later = self.later
                self.later = []
                switch result {
                case .success(.saved):
                    self.saved += 1
                    if !keepsChanges { self.draft = nil }
                    self.seen = nil
                    self.read()
                    if let restores { self.draft = restores }
                    self.undoSave = before.map { before in {
                        self.put(.whole(before, .wentBack, note: "", done: "Slot \(number) is as it was before", kept: "The save you took back is kept.", restores: old))
                    } }
                    self.listVersions()
                    self.note = Note(done: done, kept: kept, things: things, buttons: self.undoSave.map { [("Undo", $0)] } ?? [])
                    later.forEach { $0() }
                case .success(.changedMeanwhile):
                    self.fileChanged()
                    if !keepsChanges {
                        self.note = Note(text: "Silksong saved slot \(number) at the same moment, so nothing else was changed. Its new save is kept.", isTrouble: true)
                    }
                case .failure(let error):
                    self.failed(error, slot, store) { self.put(job) }
                }
            }
        }
        changed()
    }

    private func failed(_ error: Error, _ slot: Slot, _ store: Versions, again: @escaping () -> Void) {
        let why = reason(error)
        if slot.isUnfinished {
            finish(slot, store)
            note = Note(text: "The save isn’t finished, because \(why). The editor goes on with it as soon as it can. Both saves are kept.", isTrouble: true)
        } else {
            note = Note(text: "Not saved, because \(why). The game’s file is as it was\(hasChanges ? " and your changes are still here" : "").", isTrouble: true,
                        buttons: [("Try again", again)])
        }
    }

    private func finish(_ slot: Slot, _ store: Versions) {
        after?(3) { [weak self] in
            try? slot.mend(store)
            guard let self else { return }
            if slot.isUnfinished { return finish(slot, store) }
            guard self.slot.path == slot.path else { return }
            fileChanged()
            if !hasChanges { note = Note(text: "The save is finished now.") }
        }
    }

    public func saveNow() { if let pending { put(pending, anyway: true) } }

    private func stopWaiting() {
        isAsking = false
        isWaiting = false
        pending = nil
    }

    public func waitForGame() {
        isAsking = false
        isWaiting = true
        let left = changes.count
        let isWhole = if case .whole? = pending { true } else { false }
        note = Note(text: "Waiting for Silksong to quit. Then \(isWhole ? "slot \(number) is changed" : "your \(Editor.count(left, "change")) \(left == 1 ? "is" : "are") saved").",
                    buttons: [("Save now", { [weak self] in self?.saveNow() }), ("Don’t wait", { [weak self] in self?.dontSave() })])
    }

    private func gameHasQuit() {
        // Silksong saves when it quits, so what is pending has to go onto its new save.
        fileChanged()
        if isWaiting || isAsking, let pending { put(pending, anyway: true) }
    }

    public func dontSave() {
        stopWaiting()
        note = nil
    }
}

func reason(_ error: Error) -> String {
    (error as? Unreadable)?.words ?? (error as? Trouble)?.words ?? "\(error)"
}

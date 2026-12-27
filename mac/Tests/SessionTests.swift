import Core
import Darwin
import Editor
import Files

/// A folder with made-up saves, and a session on it. Nothing here waits, asks about the game or opens a window.
final class Desk {
    let path = Folder().path, session: Session
    private(set) var pauses: [Double] = []

    init(_ slots: [Int: Double] = [1: 0.6, 2: 0.3, 3: 0.02], settings: String = "") throws {
        mkdir(path + "/saves", 0o755)
        for (slot, progress) in slots { try Desk.save(progress, slot).write(path + "/saves/user\(slot).dat") }
        if !settings.isEmpty { try Array(settings.utf8).write(path + "/data/settings") }
        session = Session(book, data: path + "/data", folder: path + "/saves")
        session.gameRuns = { false }
        session.time.pause = { [unowned self] in pauses.append($0) }
        session.time.now = { [unowned self] in now() + pauses.reduce(0, +) }
    }

    nonisolated(unsafe) private static var saves: [String: [UInt8]] = [:]

    static func save(_ progress: Double, _ seed: Int) -> [UInt8] {
        let name = "\(progress) \(seed)"
        if let known = saves[name] { return known }
        saves[name] = Container.close(MadeUp.save(book, progress: progress, seed: UInt64(seed), scenes: 20), wrapped: true, aes)
        return saves[name]!
    }

    func file(_ slot: Int) -> [UInt8]? { try? readFile("\(path)/saves/user\(slot).dat") }
    func sheet(_ slot: Int) throws -> Sheet { Sheet(try Save(file: need(file(slot)), aes).player, book) }
}

extension [UInt8] {
    /// As the game does it: a new file in the place of the old one. Tests needn't wait until it is on the disk.
    func write(_ path: String) throws {
        try makeFolder(String(path[..<path.lastIndex(of: "/")!]))
        let file = open(path + ".new", O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        defer { close(file) }
        guard withUnsafeBytes({ Darwin.write(file, $0.baseAddress, count) }) == count, rename(path + ".new", path) == 0 else { throw Trouble(path) }
    }
}

func thing(_ key: String) -> Int { book[key]! }
let rosaries = thing("count:geo")

func sessionTests() {
    test("session: first start asks which slot and later ones dont") {
        let desk = try Desk()
        desk.session.start()
        expect(desk.session.place == .choosing)
        expect(desk.session.slots().map { $0.sheet == nil } == [false, false, false, true])
        desk.session.open(2)
        let again = Session(book, data: desk.path + "/data", folder: desk.path + "/saves")
        again.start()
        expect(again.place == .open && again.number == 2)
        let one = try Desk([3: 0.5])
        one.session.start()
        expect(one.session.place == .open && one.session.number == 3)
        let none = try Desk([:])
        none.session.start()
        expect(none.session.place == .noSaves)
    }

    test("session: save undo and go back") {
        let desk = try Desk(), session = desk.session, before = desk.file(1)!
        session.open(1)
        expect(session.versions.count == 1 && session.current == 0 && !session.canUndo)
        let old = session.sheet![rosaries]
        session.set(rosaries, 50_000)
        expect(session.changes == [.thing(rosaries)] && session.position == 1)
        expect(desk.file(1) == before)
        session.save()
        expect(session.note!.text.hasPrefix("1 change saved to slot 1. Your old save from today, ") && session.note!.text.hasSuffix(", is kept.") && !session.hasChanges)
        expect(session.note!.done!.big == "1 change saved to slot 1" && session.note!.done!.things == [rosaries] && session.saved == 1)
        expect(try desk.sheet(1)[rosaries] == 50_000)
        expect(session.versions.map(\.kind) == [.game, .edited] && session.current == 1)
        expect(session.title(session.versions[1]) == "Rosaries")
        expect(session.undoName == "Undo the last save")
        session.undo()
        expect(desk.file(1) == before)
        expect(session.changes == [.thing(rosaries)] && session.sheet![rosaries] == 50_000)
        expect(session.note?.text == "Slot 1 is as it was before. The save you took back is kept." && session.saved == 2)
        session.save()
        session.look(0)
        expect(session.sheet![rosaries] == old && session.draft!.sheet[rosaries] == 50_000)
        session.goBack()
        expect(desk.file(1) == before && session.seen == nil && session.sheet![rosaries] == old)
        expect(session.note!.text.hasPrefix("Slot 1 is back to ") && session.note!.text.hasSuffix("The version you left is kept."))
        // What was refused isn't "done": it stays a plain message.
        session.open(file: desk.path + "/nothing")
        expect(session.note!.isTrouble && session.note!.done == nil && session.saved == 4)
    }

    test("session: the same save again") {
        let desk = try Desk(), session = desk.session, before = desk.file(1)!
        session.open(1)
        session.copy(to: 4)
        session.open(1)
        session.copy(to: 4)
        expect(session.note?.text == "Slot 1 was copied here, to slot 4. The save before it is kept." && session.note?.isTrouble == false)
        expect(desk.file(4) == before && !session.versions.contains { $0.kind == .notUsed })
        session.set(rosaries, 50_000)
        session.goBack(0)
        expect(session.note?.isTrouble == false && !session.hasChanges)
        session.undo()
        expect(session.changes == [.thing(rosaries)] && desk.file(4) == before)
    }

    test("session: the game saves while the user edits") {
        let desk = try Desk(), session = desk.session
        session.open(1)
        session.set(rosaries, 50_000)
        let newer = Desk.save(0.7, 9)
        try newer.write(desk.path + "/saves/user1.dat")
        // Saving at that very moment must not win over the game.
        session.save()
        expect(desk.file(1) == newer)
        expect(session.note!.text.hasPrefix("Silksong saved slot 1 while you were editing. Your 1 change now sits"))
        expect(session.sheet![rosaries] == 50_000 && session.changes == [.thing(rosaries)])
        session.save()
        expect(session.note!.text.hasPrefix("1 change saved to slot 1. "))
        expect(try desk.sheet(1)[rosaries] == 50_000)
        expect(session.versions.contains { $0.print == fingerprint(newer) })
        session.goBack(0)
        try Desk.save(0.8, 10).write(desk.path + "/saves/user1.dat")
        session.goBack(0)
        expect(session.note!.text.contains("at the same moment"))
        expect(desk.file(1) == Desk.save(0.8, 10))
    }

    test("session: changes stay with their slot") {
        let desk = try Desk(), session = desk.session
        session.open(1)
        session.set(rosaries, 1)
        session.open(2)
        expect(!session.hasChanges && session.unsaved == [1])
        session.open(1)
        expect(session.sheet![rosaries] == 1 && session.unsaved == [1])
        session.dropChanges()
        expect(session.unsaved == [] && session.canRedo)
    }

    test("session: empty and damaged slots") {
        let desk = try Desk(), session = desk.session
        session.open(1)
        session.open(4)
        expect(session.place == .empty)
        session.open(1)
        session.copy(to: 4)
        expect(session.number == 4 && session.place == .open && desk.file(4) == desk.file(1))
        expect(session.note?.buttons.isEmpty == true)
        let good = desk.file(2)!
        session.open(2)
        try Array(good.prefix(good.count / 2)).write(desk.path + "/saves/user2.dat")
        session.open(2)
        expect(session.place == .damaged && session.why == "it stops halfway through")
        expect(session.lastGood?.print == fingerprint(good))
        session.goBack(session.versions.firstIndex(of: session.lastGood!))
        expect(session.place == .open && desk.file(2) == good)
    }

    test("session: a save that has gone is waited for", [true, false]) { comesBack in
        let desk = try Desk(), session = desk.session, path = desk.path + "/saves/user1.dat", good = desk.file(1)!
        var later: [() -> Void] = [], waited = 0.0
        session.after = { later.append($1); waited += $0 }
        session.open(1)
        try good.write(path)
        unlink(path)
        session.fileChanged()
        while !later.isEmpty, waited < 60 {
            expect(session.place == .open && session.number == 1, "after \(waited) s")
            if comesBack, waited > 5 { try good.write(path) }
            later.removeFirst()()
        }
        expect(session.place == (comesBack ? .open : .empty) && waited > 5 && waited <= 10, "\(waited) s")
    }

    test("session: a damaged version never goes into the slot") {
        let desk = try Desk(), session = desk.session, good = desk.file(1)!
        try Array(good[..<5000]).write(desk.path + "/saves/user1.dat")
        session.open(1)
        try good.write(desk.path + "/saves/user1.dat")
        session.open(1)
        session.goBack(try need(session.versions.firstIndex { session.sheet($0) == nil }))
        expect(desk.file(1) == good && session.note?.isTrouble == true)
    }

    test("session: a version with other things in it is not shown") {
        let desk = try Desk(), session = desk.session
        session.open(1)
        session.set(rosaries, 5)
        session.save()
        let folder = try need(session.saves).versions(1).folder, files = names(in: folder).sorted()
        try readFile(folder + "/" + files[1]).write(folder + "/" + files[0])
        session.open(2)
        session.open(1)
        expect(session.versions.count == 2 && session.sheet(session.versions[0]) == nil && session.sheet(session.versions[1]) != nil)
    }

    test("session: a save rests for a second while Silksong is open, and not at all when it is closed") {
        let desk = try Desk(), session = desk.session
        session.open(1)
        session.set(rosaries, 5)
        session.save()
        session.gameRuns = { true }
        session.set(rosaries, 6)
        session.save()
        expect(desk.pauses == [0], "\(desk.pauses)")
        session.saveNow()
        session.savesAnyway = true
        session.set(rosaries, 7)
        session.save()
        expect(desk.pauses == [0, 1, 1], "\(desk.pauses)")
        expect(try desk.sheet(1)[rosaries] == 7)
    }

    test("session: changes wait while their slot is gone") {
        let desk = try Desk(), session = desk.session, path = desk.path + "/saves/user1.dat", good = desk.file(1)!
        session.open(1)
        session.set(rosaries, 1)
        for bytes in [nil, Array(good.prefix(300)), nil, []] as [[UInt8]?] {
            if let bytes { try bytes.write(path) } else { unlink(path) }
            session.fileChanged()
            expect(session.place == (bytes == nil ? .empty : .damaged) && session.draft == nil && session.unsaved == [1])
            session.save()
            expect(desk.file(1) == bytes)
        }
        expect(session.lastGood?.print == fingerprint(good))
        try Desk.save(0.7, 4).write(path)
        session.fileChanged()
        expect(session.place == .open && session.sheet![rosaries] == 1 && session.changes == [.thing(rosaries)])
    }

    test("session: files from elsewhere") {
        let desk = try Desk(), session = desk.session
        session.open(1)
        let switchSave = MadeUp.save(book, progress: 0.4, seed: 5)
        try switchSave.write(desk.path + "/switch.json")
        session.open(file: desk.path + "/switch.json")
        expect(session.note?.text == "switch.json is now the save in slot 1. The one before it is kept.")
        expect(try Container.open(desk.file(1)!, aes).wrapped)
        expect(try Container.open(desk.file(1)!, aes).text == switchSave)
        let before = desk.file(1)
        for (name, bytes) in [("half.dat", Array(before!.prefix(5000))), ("photo.jpg", [255, 216, 255, 0]), ("none.dat", [])] {
            try bytes.write(desk.path + "/" + name)
            session.open(file: desk.path + "/" + name)
            expect(session.note?.isTrouble == true)
            expect(desk.file(1) == before)
        }
    }

    test("session: one thing comes back") {
        let desk = try Desk(), session = desk.session, needle = thing("level:nailUpgrades")
        session.open(1)
        session.apply([(.thing(rosaries), .number(7)), (.thing(needle), .number(4))], "two things")
        session.save()
        session.look(0)
        let old = session.sheet![rosaries]
        expect(session.tile(rosaries, session.sheet!).ring == .thin)
        session.bringBack(rosaries)
        expect(session.draft!.sheet[rosaries] == old && session.draft!.sheet[needle] == 4)
        expect(session.seen == 0 && session.tile(rosaries, session.sheet!).ring == .change)
        session.bringBack(rosaries)
        expect(session.draft!.sheet[rosaries] == 7 && !session.hasChanges)
    }

    test("session: a tool stays in its slot") {
        let desk = try Desk(), session = desk.session, pin = thing("tool:Straight Pin"), hunter = thing("crest:Hunter")
        session.open(1)
        session.apply([(.thing(pin), .number(0))], "x")
        session.save()
        let slot = try need(book.slots(of: hunter).indices.first { session.sheet![.open(crest: hunter, $0)].number > 0 })
        session.apply([(.thing(pin), .number(5)), (.worn, .text("Hunter")), (.slot(crest: hunter, slot), .text("Straight Pin"))], "x")
        session.save()
        session.look(session.versions.count - 2)
        session.bringBack(pin)
        expect(session.changes.count == 2)
        session.set(rosaries, 1)
        session.bringBack(pin)
        expect(session.note?.text == "Straight Pin stays as it is now.")
        expect(session.changes == [.thing(rosaries)])
    }

    /// Where the window has no save open, there is nothing a file could replace.
    test("session: a file needs a slot") {
        let desk = try Desk([1: 0.6, 2: 0.3]), session = desk.session, before = desk.file(1)
        try Desk.save(0.5, 7).write(desk.path + "/new.dat")
        session.start()
        expect(session.place == .choosing)
        session.open(file: desk.path + "/new.dat")
        expect(session.note?.isTrouble == true && session.place == .choosing && desk.file(1) == before)
        let none = Session(book, data: desk.path + "/data", folder: desk.path + "/nowhere")
        none.start()
        none.open(file: desk.path + "/new.dat")
        expect(none.note?.isTrouble == true && none.place == .noSaves)
    }

    test("session: a damaged save is not copied") {
        let desk = try Desk(), session = desk.session, before = desk.file(2)
        try Array(desk.file(1)!.prefix(9000)).write(desk.path + "/saves/user1.dat")
        session.open(1)
        session.copy(to: 2)
        expect(session.note?.isTrouble == true && desk.file(2) == before && session.number == 1)
    }

    test("session: another folder waits for unsaved changes") {
        let desk = try Desk(), session = desk.session
        try Desk.save(0.5, 7).write(desk.path + "/other/user2.dat")
        session.open(1)
        session.set(rosaries, 5)
        session.open(2)
        session.choose(folder: desk.path + "/other")
        expect(session.note?.isTrouble == true && session.unsaved == [1] && session.number == 2)
        session.open(1)
        session.dropChanges()
        session.choose(folder: desk.path + "/other")
        expect(session.number == 2 && session.place == .open && desk.session.settings.folder == desk.path + "/other")
    }

    test("session: another slot waits for the save") {
        let desk = try Desk(), session = desk.session
        var work: [() -> Void] = []
        session.away = { work.append($0) }
        func finish() { while !work.isEmpty { work.removeFirst()() } }
        session.open(1)
        finish()
        session.set(rosaries, 5)
        session.save()
        session.open(2)
        finish()
        expect(session.number == 2 && session.unsaved == [] && !session.isBusy)
        expect(try desk.sheet(1)[rosaries] == 5)
        session.open(1)
        finish()
        session.set(rosaries, 6)
        chmod(desk.path + "/saves", 0o555)
        session.save()
        session.open(2)
        finish()
        chmod(desk.path + "/saves", 0o755)
        expect(session.number == 1 && session.note?.isTrouble == true && session.changes == [.thing(rosaries)], "a save that failed is told, where it happened")
    }

    test("session: a date of1970 is not an empty slot") {
        let desk = try Desk()
        utimes(desk.path + "/saves/user1.dat", [timeval(tv_sec: 0, tv_usec: 0), timeval(tv_sec: 0, tv_usec: 0)])
        expect(desk.session.slots().map(\.isEmpty) == [false, false, false, true])
    }

    test("session: silksong is open") {
        let desk = try Desk(), session = desk.session, before = desk.file(1)
        var runs = true, quits: (() -> Void)?
        session.gameRuns = { runs }
        session.whenGameQuits = { quits = $0 }
        session.open(1)
        session.set(rosaries, 5)
        session.save()
        expect(session.isAsking && desk.file(1) == before)
        session.dontSave()
        expect(!session.isAsking && session.hasChanges)
        session.save()
        session.saveNow()
        expect(try desk.sheet(1)[rosaries] == 5)
        session.set(rosaries, 6)
        session.save()
        session.waitForGame()
        expect(session.isWaiting && !session.isAsking)
        // The game saves once more as it quits, and the change goes on top of that.
        try Desk.save(0.9, 12).write(desk.path + "/saves/user1.dat")
        runs = false
        quits!()
        expect(!session.isWaiting && session.note!.text.hasPrefix("1 change saved to slot 1. "))
        let sheet = try desk.sheet(1), newest = Sheet(try Save(file: Desk.save(0.9, 12), aes).player, book)
        expect(sheet[rosaries] == 6 && sheet.completion == newest.completion)
    }

    test("session: silksong quits while the question is there") {
        let desk = try Desk(), session = desk.session
        var runs = true, quits: (() -> Void)?
        session.gameRuns = { runs }
        session.whenGameQuits = { quits = $0 }
        session.open(1)
        session.set(rosaries, 6)
        session.save()
        expect(session.isAsking)
        runs = false
        quits?()
        expect(!session.isAsking && !session.hasChanges)
        expect(try desk.sheet(1)[rosaries] == 6)

        runs = true
        session.set(rosaries, 7)
        session.save()
        session.dontSave()
        runs = false
        quits?()
        expect(session.hasChanges)
        expect(try desk.sheet(1)[rosaries] == 6)
    }

    test("session: the game saves while the question is there", [true, false]) { waitsFirst in
        let desk = try Desk(), session = desk.session
        session.gameRuns = { true }
        session.open(1)
        session.set(rosaries, 6)
        session.save()
        if waitsFirst { session.waitForGame() }
        try Desk.save(0.9, 12).write(desk.path + "/saves/user1.dat")
        session.fileChanged()
        session.saveNow()
        let sheet = try desk.sheet(1), newest = Sheet(try Save(file: Desk.save(0.9, 12), aes).player, book)
        expect(sheet[rosaries] == 6 && sheet.completion == newest.completion)
        expect(!session.hasChanges && !session.isAsking && !session.isWaiting)
    }

    /// Silksong saves at every bench.
    test("session: waiting goes on through saves and changes") {
        let desk = try Desk(), session = desk.session
        var runs = true, quits: (() -> Void)?
        session.gameRuns = { runs }
        session.whenGameQuits = { quits = $0 }
        session.open(1)
        session.set(rosaries, 6)
        session.save()
        session.waitForGame()
        try Desk.save(0.8, 11).write(desk.path + "/saves/user1.dat")
        session.fileChanged()
        expect(session.isWaiting && session.note?.buttons.map(\.name) == ["Save now", "Don’t wait"])
        session.set(thing("shards:ShellShards"), 7)
        expect(session.isWaiting && session.note?.text == "Waiting for Silksong to quit. Then your 2 changes are saved.")
        session.undo()
        session.undo()
        expect(!session.isWaiting && session.note == nil)
        session.redo()
        session.save()
        session.waitForGame()
        try Container.close(session.draft!.text, wrapped: true, aes).write(desk.path + "/saves/user1.dat")
        session.fileChanged()
        expect(!session.isWaiting && !session.hasChanges)
        runs = false
        quits!()
        expect(session.versions.allSatisfy { $0.kind == .game })
    }

    test("session: going back waits for silksong too") {
        let desk = try Desk(), session = desk.session, first = desk.file(1)
        var runs = false, quits: (() -> Void)?
        session.gameRuns = { runs }
        session.whenGameQuits = { quits = $0 }
        session.open(1)
        session.set(rosaries, 5)
        session.save()
        session.set(rosaries, 6)
        runs = true
        session.look(0)
        session.goBack()
        session.waitForGame()
        expect(session.note?.text == "Waiting for Silksong to quit. Then slot 1 is changed.")
        runs = false
        quits!()
        expect(desk.file(1) == first && !session.hasChanges)
        session.undo()
        expect(session.sheet![rosaries] == 6 && session.changes == [.thing(rosaries)])
        expect(try desk.sheet(1)[rosaries] == 5)
    }

    /// "Undo" in the message would put an older save over the one the game has just made.
    test("session: a new save by the game ends undo of the last save") {
        let desk = try Desk(), session = desk.session
        session.open(1)
        session.set(rosaries, 5)
        session.save()
        expect(session.note?.buttons.map(\.name) == ["Undo"] && session.canUndo)
        try Desk.save(0.9, 12).write(desk.path + "/saves/user1.dat")
        session.fileChanged()
        expect(session.note?.buttons.isEmpty != false && !session.canUndo)
    }

    test("session: numbers above the limit") {
        let desk = try Desk(), session = desk.session, shards = thing("shards:ShellShards")
        session.open(1)
        session.set(shards, 5000)
        expect(session.sheet![shards] == 5000)
        session.settings.over = false
        session.set(shards, 4999)
        expect(session.sheet![shards] == 4999, "what is above the limit already isn't brought down to it")
        session.set(shards, 6000)
        expect(session.sheet![shards] == 4999)
        session.undo()
        session.undo()
        session.set(shards, 5000)
        expect(session.sheet![shards] == book.limit(shards, in: session.draft!.now)!)
    }

    /// A number that was typed is taken as it is, or the message says what became of it.
    test("session: what was typed is never quietly changed") {
        let desk = try Desk(), session = desk.session, masks = thing("level:maxHealthBase"), shards = thing("shards:ShellShards")
        session.open(1)
        session.set(rosaries, typed: "77,777")
        expect(session.sheet![rosaries] == 77_777 && session.note == nil)
        session.set(rosaries, typed: "50k")
        expect(session.sheet![rosaries] == 50_000 && session.note == nil)
        for word in ["1.5", "lots", "-3", "+3", "1e99", "k", " "] {
            session.note = nil
            session.set(rosaries, typed: word)
            expect(session.note?.text == "“\(word)” doesn’t fit Rosaries, so it stays 50,000." && session.note!.isTrouble, "\(word)")
            expect(session.sheet![rosaries] == 50_000)
        }
        session.set(masks, typed: "50")
        expect(session.sheet![masks] == 10 && session.note?.text == "Masks goes from 5 to 10, so 50 became 10.")
        session.settings.over = false
        session.set(shards, typed: "5000")
        let most = book.limit(shards, in: session.draft!.now)!
        expect(session.sheet![shards] == most && session.note?.text == "The game carries \(grouped(most)) at most, so 5,000 became \(grouped(most)).")
        session.note = nil
        session.set(shards, typed: "")
        expect(session.sheet![shards] == most && session.note == nil)
    }

    test("session: settings survive") {
        let desk = try Desk()
        desk.session.settings.keep = .month
        desk.session.settings.look = .dark
        desk.session.settings.asks = false
        desk.session.settings.slot = 3
        let again = Settings(desk.path + "/data/settings")
        expect(again == desk.session.settings)
        expect(Settings(desk.path + "/nothing") == Settings())
    }

    test("session: a full strip stays in order") {
        let desk = try Desk(), session = desk.session
        session.open(1)
        for number in 1...12 { session.set(rosaries, number); session.save() }
        expect(session.versions.count == 13 && session.current == 12)
        session.rename(session.versions[3], "Before / after 100%")
        expect(session.versions[3].name == "Before / after 100%")
        session.look(3)
        session.step(1)
        expect(session.seen == 4)
        session.look(11)
        session.step(1)
        expect(session.seen == nil)
        expect(session.versions.map(\.time) == session.versions.map(\.time).sorted())
    }
}

func anyOrderTests() {
    test("any order: every thing comes back and can be left", [(0.95, 0.3), (0.3, 0.95), (0.5, 0.6)].flatMap { pair in (0..<3).map { (pair.0, pair.1, $0) } }) { (old, new, part) in
        let desk = try Desk([1: old]), session = desk.session
        session.open(1)
        let then = session.sheet!
        try Desk.save(new, 9).write(desk.path + "/saves/user1.dat")
        session.fileChanged()
        session.look(0)
        for i in book.things.indices where i % 3 == part && session.draft!.was[i] != then[i] {
            session.bringBack(i)
            expect(session.draft!.sheet[i] == then[i], "\(book.things[i].name)")
            session.bringBack(i)
            expect(session.changes == [], "\(book.things[i].name)")
            session.dropChanges()
        }
    }

    /// Every save that was ever in a slot is still there at the end of each step.
    test("any order: every save is kept", Array(1...40)) { day in
        var dice = Dice(UInt64(day)), seen: [Int: Set<String>] = [:], done: [String] = []
        let desk = try Desk([1: 0.5, 2: 0.2]), session = desk.session
        session.open(1)
        for _ in 0..<14 {
            let slot = session.number, other = Int.random(in: 1...4, using: &dice), version = Int.random(in: 0..<max(1, session.versions.count), using: &dice)
            switch Int.random(in: 0..<9, using: &dice) {
            case 0, 1:
                let i = Int.random(in: book.things.indices, using: &dice)
                done.append("change \(book.things[i].name)")
                session.set(i, Int.random(in: book.things[i].range, using: &dice))
            case 2, 3:
                done.append("save")
                let sheet = session.sheet
                session.save()
                if session.note?.text.contains("saved to slot") == true { expect(try desk.sheet(slot) == sheet && !session.hasChanges, "\(done)") }
            case 4: done.append("undo"); session.undo()
            case 5: done.append("back to \(version)"); session.goBack(version)
            case 6: done.append("copy to \(other)"); session.copy(to: other)
            case 7: done.append("open \(other)"); session.open(other)
            default:
                done.append("the game saves \(slot)")
                // Nobody promises to keep what the game itself writes over before the editor has seen it.
                desk.file(slot).map { _ = seen[slot]?.remove(fingerprint($0)) }
                try Desk.save([0.2, 0.5, 0.8].randomElement(using: &dice)!, Int.random(in: 1...6, using: &dice)).write("\(desk.path)/saves/user\(slot).dat")
                if Bool.random(using: &dice) { session.fileChanged() }
            }
            for slot in 1...4 {
                guard let now = desk.file(slot).map(fingerprint) else { continue }
                seen[slot, default: []].insert(now)
                let kept = Set(session.saves!.versions(slot).all().map(\.print))
                expect(seen[slot]!.subtracting([now]).isSubset(of: kept), "slot \(slot) after \(done)")
            }
            expect(!names(in: desk.path + "/saves").contains { $0.hasPrefix(".") }, "\(done)")
        }
    }
}

func terminalTests() {
    func run(_ desk: Desk, _ words: String...) -> String {
        do { return try Commands(desk.session, anyway: false).run(words).text } catch { return "! " + error.words }
    }

    test("terminal: every command") {
        let desk = try Desk()
        expect(run(desk, "list").split(separator: "\n").count == 4)
        expect(run(desk, "show", "1", "rosaries").hasPrefix("Rosaries"))
        expect(run(desk, "show", "1").split(separator: "\n").count == book.things.count + 1)
        expect(run(desk, "show", "4") == "! Slot 4 is empty.")
        expect(run(desk, "set", "1", "rosarys=5").contains("Did you mean \"Rosaries\"?"))
        expect(run(desk, "set", "1", "rosaries=lots").hasPrefix("! \"lots\" doesn’t fit Rosaries."))
        expect(run(desk, "set", "1", "rosaries=50k", "tools=all", "act=act iii").contains(" saved to slot 1. Your old save from "))
        let sheet = try desk.sheet(1)
        expect(sheet[rosaries] == 50_000 && sheet[thing("act:act")] == 2)
        expect(book.sections[1].things.allSatisfy { book.has($0, sheet) })
        expect(run(desk, "set", "1", "rosaries=50000") == "Nothing to change.")
        expect(run(desk, "versions", "1").split(separator: "\n").count == 2)
        expect(run(desk, "name", "1", "0", "Rich") == "Done.")
        expect(run(desk, "versions", "1").contains("Rich"))
        expect(run(desk, "back", "1").hasPrefix("Slot 1 is back to"))
        expect(try desk.sheet(1)[rosaries] != 50_000)
        expect(run(desk, "check", "1").hasSuffix("The two are the same."))
        expect(run(desk, "copy", "1", "4") == "Slot 1 was copied here, to slot 4.")
        expect(run(desk, "export", "1", desk.path + "/out.json").hasSuffix("out.json."))
        expect(run(desk, "export", "1", desk.path + "/out.json").hasSuffix("is there already."))
        expect(run(desk, "open", "2", desk.path + "/out.json").hasPrefix("out.json is now the save in slot 2."))
        expect(run(desk, "dance", "1").hasPrefix("! There is no command"))
        expect(run(desk, "overview", "9").hasPrefix("! "))
        desk.session.gameRuns = { true }
        expect(run(desk, "set", "2", "rosaries=1").hasPrefix("! Silksong is open."))
    }

    /// The window and the command line share a folder. What one command needs isn't what the user chose.
    test("terminal: the settings of the window stay as they are") {
        let desk = try Desk(settings: "slot 3\nasks no\nkeep The last 100\n"), file = desk.path + "/data/settings", before = try readFile(file)
        expect(run(desk, "set", "1", "rosaries=7").contains(" saved to slot 1. "))
        expect(try readFile(file) == before)
        desk.session.gameRuns = { true }
        expect(run(desk, "set", "1", "rosaries=8").hasPrefix("! Silksong is open."))
        expect(try desk.sheet(1)[rosaries] == 7)
        let window = Session(book, data: desk.path + "/data", folder: desk.path + "/saves")
        window.start()
        window.settings.larger = true
        expect(Settings(file).folder == nil && Settings(file).larger)
    }

    test("terminal: versions include the games own copies") {
        let desk = try Desk()
        try Desk.save(0.5, 1).write(desk.path + "/saves/user1.dat.bak1")
        utimes(desk.path + "/saves/user1.dat.bak1", [timeval(tv_sec: 1000, tv_usec: 0), timeval(tv_sec: 1000, tv_usec: 0)])
        expect(run(desk, "versions", "1").split(separator: "\n").count == 2)
    }

    test("terminal: the last word counts") {
        let desk = try Desk(), old = try desk.sheet(1)[rosaries]
        expect(run(desk, "set", "1", "tools=off", "Silkspear=on").contains(" saved to slot 1. "))
        expect(try desk.sheet(1)[thing("tool:Silk Spear")] == 1)
        expect(run(desk, "set", "1", "rosaries=5", "rosaries=\(old)") == "Nothing to change.")
    }

    test("terminal: wrong words are answered") {
        let desk = try Desk(), before = desk.file(1), path = desk.path
        expect(run(desk, "dance") == "! There is no command called \"dance\". silksong help lists them.")
        expect(run(desk, "set", "1", "rosaries=8.9").contains("whole number"))
        expect(run(desk, "set", "1", "completionPercentage=99").hasPrefix("! "))
        expect(run(desk, "export", "1", "/nowhere/here.json").hasPrefix("! /nowhere/here.json"))
        expect(desk.file(1) == before)
        try Array(before!.prefix(9000)).write(path + "/saves/user3.dat")
        expect(run(desk, "copy", "3", "1").hasPrefix("! Slot 3 can’t be read") && desk.file(1) == before)
    }

    /// Other tools write JSON with line breaks. The game doesn't mind them.
    test("terminal: json with line breaks") {
        let desk = try Desk(), text = String(decoding: try Save(file: desk.file(1)!, aes).text, as: UTF8.self)
        try Array(text.replacing("{\"playerData\":{", with: "{\n  \"playerData\": {\n    ").utf8).write(desk.path + "/saves/user1.dat")
        expect(run(desk, "check", "1").hasSuffix("The two are the same."))
    }

    test("terminal: a value without a tile") {
        let desk = try Desk()
        desk.session.open(1)
        let name = try need(book.fields(in: desk.session.draft!.now).first { desk.session.draft!.now[$0] == .bool(false) })
        expect(run(desk, "set", "1", "\(name)=yes").contains("\(name)  false to true"))
        expect(run(desk, "show", "1", name) == "\(name)  true")
        expect(run(desk, "set", "1", "\(name)=7").hasPrefix("! \"7\" doesn’t fit"))
    }
}

func overviewTests() {
    /// The same count as the headings on the board, for saves from nothing to everything.
    test("overview: counts what the board counts", [0, 0.02, 0.3, 0.6, 1]) { progress in
        let desk = try Desk([1: progress]), session = desk.session
        session.open(1)
        let facts = session.overview!, sheet = session.sheet!
        expect(facts.parts.map(\.name) == book.sections.map(\.name) && facts.all == book.things.count)
        for (part, section) in zip(facts.parts, book.sections) {
            expect(part.missing == section.things.filter { !book.has($0, sheet) }.count && part.here + part.missing == section.things.count)
        }
        expect(facts.missing == facts.parts.map(\.missing).reduce(0, +) && facts.complete == sheet.completion)
        expect(facts.most.map { facts.parts[$0].missing } == facts.parts.map(\.missing).max().flatMap { $0 == 0 ? nil : $0 })
        expect(facts.nearest.map { facts.parts[$0].missing } == facts.parts.map(\.missing).filter { $0 > 0 }.min())
    }

    test("overview: follows the changes") {
        let desk = try Desk(), session = desk.session
        session.open(1)
        let before = session.overview!
        session.give(book.sections[4].things, book.sections[4].name)
        expect(session.overview!.parts[4].missing == 0 && session.overview!.parts[4].words == "\(book.sections[4].name), all \(before.parts[4].all) here")
        expect(session.overview!.missing == before.missing - before.parts[4].missing)
        session.give(book.things.indices, "Everything")
        expect(session.overview!.whatIsMissing == "Nothing is missing" && session.overview!.most == nil && session.overview!.nearest == nil)
        session.open(4)
        expect(session.overview == nil)
    }

    test("overview: play time in words", [(0, "0 min", "of play, in "), (59, "59 min", "of play, in "), (60, "1 h", "of play, in "), (2066, "34 h", "26 min of play, in "), (59_999, "999 h", "59 min of play, in ")]) { (minutes, big, words) in
        let desk = try Desk(), session = desk.session
        session.open(1)
        session.set(book.things.firstIndex { $0.kind == .time }!, minutes)
        let facts = session.overview!
        expect(facts.minutes == minutes && facts.time.big == big && facts.time.words == words + facts.act)
    }

    test("overview: in terminal") {
        let desk = try Desk()
        let answer = try Commands(desk.session, anyway: false).run(["overview", "1"]), facts = desk.session.overview!
        expect(answer.text.split(separator: "\n").count == 3 + book.sections.count && answer.text.hasPrefix("Slot 1, \(facts.complete)% complete\n"))
        expect(answer.text.contains(facts.whatIsMissing) && facts.parts.allSatisfy { answer.text.contains($0.words) })
        expect(answer.json.written.contains("\"missing\":\(facts.missing)"))
    }
}

func boardTests() {
    test("board: everything fits", [(1140.0, 578.0), (900, 420), (1240, 560), (1400, 700), (1880, 900), (2520, 1200)]) { (width, height) in
        let layout = Layout(book, width: width, height: height)
        expect(layout.pitch >= 17 || width < 1000)
        expect(layout.height <= height + 6 && layout.width <= width + 0.01)
        expect(Set(layout.tiles.map { "\($0.x) \($0.y)" }).count == book.things.count)
        expect(layout.tiles.allSatisfy { $0.x >= 0 && $0.x + layout.pitch <= width + 2 && $0.y >= 28 })
    }

    test("board: larger") {
        let layout = Layout(book, width: 1140, height: 578, larger: true)
        expect(layout.pitch > Layout(book, width: 1140, height: 578).pitch && layout.height > 578)
        expect(layout.width <= 1140)
    }

    test("board: arrows reach everything") {
        let layout = Layout(book, width: 1140, height: 578)
        var seen: Set = [0], left = [0]
        while let tile = left.popLast() {
            for (dx, dy) in [(1.0, 0.0), (-1, 0), (0, 1), (0, -1)] {
                if let next = layout.next(from: tile, dx, dy), seen.insert(next).inserted { left.append(next) }
            }
        }
        expect(seen.count == book.things.count)
    }
}

import Core
import Darwin
import Files

let gameRuns: [[World.GameStep]] = [
    [.replaces], [.moves, .moved], [.empties, .writes], [.moves, .dies], [.empties, .dies],
    [.replaces, .replaces], [.replaces, .empties, .writes], [.empties, .writes, .moves, .moved], [.empties, .dies, .replaces],
    [.opens, .empties, .writes], [.opens, .dies, .replaces], [.opens, .empties, .dies], [.opens, .empties, .writes, .replaces],
]

/// Which step can come after which in `Saving.tla`. `name` is the second half of its Write.
private let follows: [String: Set<String>] = [
    "lock": ["rest", "keepMine"], "keepMine": ["write"], "write": ["name"], "name": ["swap"], "swap": ["rest"],
    "rest": ["look"], "look": ["look", "keepOut", "drop", "swap", "turn"], "keepOut": ["drop"], "turn": ["swap"], "drop": ["keepMine", "lock"],
]

func slotTests() {
    func world() throws -> (World, base: [UInt8], mine: [UInt8]) {
        let world = World(Folder().path)
        return (world, try need(world.slot.read()), World.save("editor", 1))
    }

    test("slot: a quiet save keeps both saves, the note and the file's mode") {
        let (world, base, mine) = try world()
        chmod(world.slot.path, 0o600)
        expect(try world.slot.put(mine, over: base, .edited, note: "Rosaries", world.versions) == .saved)
        expect(try world.slot.read() == mine)
        expect(world.versions.all().map(\.kind) == [.game, .edited])
        expect(try world.versions.read(world.versions.all()[0]) == base)
        expect(world.versions.note(world.versions.all()[1]) == "Rosaries")
        expect(world.left == 0)
        var info = stat()
        stat(world.slot.path, &info)
        expect(info.st_mode & 0o777 == 0o600)
    }

    test("slot: the same save again writes nothing, but still looks at what is there") {
        let (world, base, other) = try world()
        expect(try world.slot.put(base, over: base, .file, world.versions) == .saved)
        expect(world.versions.all().map(\.kind) == [.game] && world.left == 0)
        world.game(.replaces)
        let newer = try need(world.slot.read())
        expect(try world.slot.put(base, over: base, .file, world.versions) == .changedMeanwhile)
        expect(try world.slot.put(other, over: newer, .edited, world.versions) == .saved)
    }

    // A wrong clock on another computer, a disk in another time zone, or a file that lost its date.
    test("slot: a wrong date mixes up neither the order nor the waiting", [5.5 * 3600, 3, -1e9 * 3, -3600]) { ahead in
        let (world, good, mine) = try world()
        func date() { let time = timeval(tv_sec: Int(now() + ahead), tv_usec: 0); utimes(world.slot.path, [time, time]) }
        try world.versions.keep(World.save("game", 9), .game, time: now() - 60)
        date()
        expect(try world.slot.put(mine, over: good, .edited, world.versions) == .saved)
        expect(try world.slot.put(World.save("editor", 2), over: mine, .edited, world.versions) == .saved)
        expect(try world.versions.all().map { try world.versions.read($0) } == [World.save("game", 9), good, mine, World.save("editor", 2)])
        world.game(.empties)
        world.game(.dies)
        date()
        let broken = try need(world.slot.read())
        world.waited = 0
        expect(try world.slot.put(good, over: broken, .wentBack, world.versions) == .saved)
        expect(world.waited < 16 && world.left == 0, "\(world.waited) s")
    }

    test("slot: a save goes into an empty slot, but never over one that came meanwhile") {
        let (world, other, mine) = try world()
        unlink(world.slot.path)
        expect(try world.slot.read() == nil)
        expect(try world.slot.put(mine, over: nil, .file, world.versions) == .saved)
        expect(try world.slot.read() == mine)
        expect(try world.slot.put(other, over: nil, .file, world.versions) == .changedMeanwhile)
        expect(try world.slot.read() == mine)
    }

    // An empty slot isn't what the user was looking at.
    test("slot: when the save has gone, the edit stays out") {
        let (world, base, mine) = try world()
        world.slot.before = { if $0 == "swap", world.can(.moves) { world.game(.moves); world.game(.dies) } }
        expect(try world.slot.put(mine, over: base, .edited, world.versions) == .changedMeanwhile)
        expect(try world.slot.read() == nil)
        expect(world.left == 0 && world.versions.all().last?.kind == .notUsed)
        expect(try world.slot.put(mine, over: nil, .edited, world.versions) == .saved)
    }

    test("slot: the game writes over a broken save while it is replaced") {
        let (world, good, _) = try world()
        world.game(.empties)
        world.game(.dies)
        let broken = try need(world.slot.read())
        world.game(.moves)
        rename(world.folder + "/user1.dat.bak1", world.slot.path)
        var looks = 0
        world.slot.before = { step in
            if step == "swap", world.can(.dies) { world.game(.dies); world.game(.empties) }
            if step == "look" { looks += 1 }
            if looks == 3, world.can(.writes) { world.game(.writes) }
        }
        expect(try world.slot.put(good, over: broken, .wentBack, world.versions) == .changedMeanwhile)
        expect(try world.slot.read() == World.save("game", 1))
        expect(world.left == 0)
    }

    test("slot: what can't be kept stays in the folder until it can") {
        let (world, base, mine) = try world()
        var swaps = 0
        world.slot.before = { step in
            if step == "swap", swaps < 2 { world.game(.replaces); swaps += 1 }
            if step == "keepOut" { chmod(world.versions.folder, 0o500) }
        }
        expect(try world.slot.put(mine, over: base, .edited, world.versions) == .changedMeanwhile)
        expect(try world.slot.read() == World.save("game", 2))
        expect(world.left == 1 && world.slot.isUnfinished)
        expect(world.problems([(mine, base, .changedMeanwhile)]) == [])
        chmod(world.versions.folder, 0o755)
        world.slot.before = { _ in }
        try world.slot.mend(world.versions)
        expect(world.left == 0 && !world.slot.isUnfinished)
        expect(world.problems([(mine, base, .changedMeanwhile)]) == [])
        expect(world.versions.has(fingerprint(World.save("game", 1))))
    }

    test("slot: another window saved first") {
        let (world, base, first) = try world(), second = World.save("editor", 2)
        expect(try world.slot.put(first, over: base, .edited, world.versions) == .saved)
        expect(try world.slot.put(second, over: base, .edited, world.versions) == .changedMeanwhile)
        expect(try world.slot.read() == first)
        expect(world.problems([(first, base, .saved), (second, base, .changedMeanwhile)]) == [])
        expect(world.versions.all().last?.kind == .notUsed)
    }

    test("slot: a link stays a link") {
        let (world, base, mine) = try world(), link = Folder().path + "/user1.dat"
        symlink(world.slot.path, link)
        var slot = Slot(link)
        slot.time = world.slot.time
        expect(try slot.put(mine, over: base, .edited, world.versions) == .saved)
        expect(try world.slot.read() == mine)
        var info = stat()
        expect(lstat(link, &info) == 0 && info.st_mode & S_IFMT == S_IFLNK)
    }

    test("slot: a folder that can't be written is left alone, and the trouble says where") {
        let (world, base, mine) = try world()
        chmod(world.folder, 0o500)
        defer { chmod(world.folder, 0o755) }
        do { _ = try world.slot.put(mine, over: base, .edited, world.versions); expect(false, "it was written") } catch {
            expect(error as? Trouble == Trouble(world.slot.folder + "/.user1.dat.part", code: EACCES), "\(error)")
        }
        expect(try world.slot.read() == base && world.left == 0)
        expect(world.versions.all().last?.kind == .notUsed)
    }

    test("slot: the game saves at every step", gameRuns.flatMap { run in (1...3).map { (run, $0) } }) { (run, pace) in
        for start in 0..<24 {
            let (world, base, mine) = try world()
            var step = 0, next = 0, steps: [String] = []
            world.hurries = run.contains(.dies)
            world.slot.before = { name in
                expect(world.isWholeNow(), "half a save in the slot at \(name), \(run) from step \(start)")
                steps.append(name)
                if (step >= start && (step - start) % pace == 0) || (name == "rest" && world.hasJustOpened), next < run.count, world.can(run[next]) { world.game(run[next]); next += 1 }
                step += 1
            }
            let outcome = try world.slot.put(mine, over: base, .edited, world.versions)
            while next < run.count, world.can(run[next]) { world.game(run[next]); next += 1 }
            try world.slot.mend(world.versions)
            let problems = world.problems([(mine, base, outcome)])
            expect(problems == [] && world.left == 0, "\(problems), \(world.left) left, \(run) from step \(start)")
            for pair in zip(steps, steps.dropFirst()) { expect(follows[pair.0]?.contains(pair.1) == true, "\(pair) isn't in Saving.tla") }
            if start >= step { break }
        }
    }

    /// The save folder as a killed editor would leave it at each step, with the game at each step before it.
    /// Two pictures with the same files in the same order are the same picture, and are tried once.
    func leftovers(_ game: [World.GameStep], _ use: (World, _ edit: (save: [UInt8], from: [UInt8]), _ outcome: Slot.Outcome?, _ step: Int, String) throws -> Void) throws {
        let folder = Folder()
        var known: Set<String> = []
        for comes in 0..<30 {
            let world = World("\(folder.path)/\(comes)"), base = try need(world.slot.read()), mine = World.save("editor", 1)
            var step = 0, next = 0, pictures: [(path: String, step: Int, outcome: Slot.Outcome?)] = []
            func picture(_ outcome: Slot.Outcome? = nil) {
                guard known.insert("\(world.shows) \(outcome.map { "\($0)" } ?? "")").inserted else { return }
                pictures.append(("\(world.root)-\(step)", step, outcome))
                expect(clonefile(world.root, pictures.last!.path, 0) == 0, "clonefile \(errno)")
            }
            world.hurries = game.contains(.dies)
            world.slot.before = {
                if step >= comes || ($0 == "rest" && world.hasJustOpened), next < game.count, world.can(game[next]) { world.game(game[next]); next += 1 }
                if step >= comes { picture() }
                step += 1
            }
            let outcome = try world.slot.put(mine, over: base, .edited, world.versions)
            while next < game.count, world.can(game[next]) { world.game(game[next]); next += 1 }
            picture(outcome)
            for picture in pictures { try use(World(picture.path, fresh: false), (mine, base), picture.outcome, picture.step, "killed at \(picture.step), game at \(comes)") }
            if game.isEmpty || comes >= step { break }
        }
    }

    test("killed: at every step", [[]] + gameRuns) { game in
        var pictures = 0
        try leftovers(game) { world, edit, outcome, _, when in
            pictures += 1
            expect(world.isWholeNow(), when)
            let problems = world.problems([(edit.save, edit.from, outcome)])
            expect(problems == [], "\(problems), \(when)")
            let copy = world.root + "-mends"
            expect(clonefile(world.root, copy, 0) == 0, "clonefile \(errno)")
            for (world, mends) in [(World(copy, fresh: false), true), (world, false)] {
                // The game died with the editor.
                world.hurries = true
                if mends {
                    try world.slot.mend(world.versions)
                    let problems = world.problems([(edit.save, edit.from, nil)])
                    expect(problems == [] && world.left == 0, "\(problems) after starting again, \(when)")
                }
                // The next save has to work as if nothing had happened, also when it is the one that finds the leftovers.
                guard let now = try world.slot.read() else { continue }
                let next = World.save("editor", 2), outcome = try world.slot.put(next, over: now, .edited, world.versions)
                expect(outcome == .saved || !mends, when)
                expect(try world.slot.read() == next || outcome != .saved, when)
                let after = world.problems([(edit.save, edit.from, nil), (next, now, outcome)])
                expect(after == [] && world.left == 0, "\(after) at the next save, \(when)")
            }
        }
        expect(pictures >= 6, "only \(pictures) pictures")
    }

    // The pictures above stand for this: a real SIGKILL.
    test("killed: a killed editor leaves just what the pictures show", [[], [.replaces]]) { (game: [World.GameStep]) in
        var kills = 0
        try leftovers(game) { picture, edit, outcome, dies, when in
            guard outcome == nil, game.isEmpty || when.hasSuffix("game at 0") else { return }
            let world = World(Folder().path)
            let status = ended(apart(["dies", world.root, "\(dies)"] + game.map(\.rawValue)))
            expect(status == SIGKILL && world.shows == picture.shows, when)
            let lock = open(world.folder, O_RDONLY)
            expect(flock(lock, LOCK_EX | LOCK_NB) == 0, "the lock died with it, \(when)")
            close(lock)
            kills += 1
        }
        expect(kills >= 5, "only \(kills) kills")
    }

    // What a power cut leaves can't be tried here. This is what the promise of macOS needs: every file is flushed, whole, before anything else happens.
    test("slot: every file is flushed before the next step", [[], [.replaces]]) { (game: [World.GameStep]) in
        let (world, base, mine) = try world(), usual = flush
        var flushed: [UInt64: Int64] = [:], next = 0
        func look(_ path: String) -> stat { var info = stat(); stat(path, &info); return info }
        defer { flush = usual }
        flush = { var info = stat(); fstat($0, &info); flushed[info.st_ino] = info.st_size; return 0 }
        func all(_ when: String) {
            for folder in [world.folder, world.versions.folder] {
                for name in names(in: folder) {
                    let info = look(folder + "/" + name)
                    guard info.st_mode & S_IFMT == S_IFREG, !world.games.contains(info.st_ino) else { continue }
                    expect(flushed[info.st_ino] == info.st_size, "\(name) at \(when)")
                }
            }
        }
        world.slot.before = {
            all($0)
            if $0 == "swap", next < game.count { world.game(game[next]); next += 1 }
        }
        _ = try world.slot.put(mine, over: base, .edited, world.versions)
        all("the end")
        expect(flushed.count >= 3)
    }

    test("many: two windows at every step", Array(0...8)) { start in
        let (world, base, mine) = try world(), saves = [mine, World.save("editor", 2)], versions = world.versions
        var turn: [Int32] = [0, 0], second = world.slot, other: Slot.Outcome?, wait: (() -> Void)?, step = 0
        pipe(&turn)
        world.slot.time.pause = { if $0 > 0 { usleep(200) } }
        // The first one goes on when the second is through, or has to wait for it.
        second.rest = 0
        second.time.pause = { if $0 > 0 { write(turn[1], "w", 1); usleep(200) } }
        world.slot.before = { _ in
            if step == start {
                wait = thread {
                    other = try? second.put(saves[1], over: base, .edited, versions)
                    write(turn[1], "d", 1)
                }
                var byte: UInt8 = 0
                read(turn[0], &byte, 1)
            }
            step += 1
        }
        let first = try world.slot.put(saves[0], over: base, .edited, versions)
        try need(wait)()
        turn.forEach { close($0) }
        let outcomes = [first, other]
        expect(outcomes.count { $0 == .saved } == 1 && outcomes.count { $0 == .changedMeanwhile } == 1, "\(outcomes)")
        expect(try world.slot.read() == saves[outcomes[0] == .saved ? 0 : 1])
        expect(world.problems(zip(saves, outcomes).map { ($0, base, $1) }) == [] && world.left == 0)
    }

    test("many: a window that is held up says so and changes nothing") {
        let (world, base, mine) = try world(), lock = open(world.folder, O_RDONLY)
        flock(lock, LOCK_EX)
        do { _ = try world.slot.put(mine, over: base, .edited, world.versions); expect(false, "it was saved") } catch {
            expect((error as? Trouble)?.words == "another window is still saving", "\(error)")
        }
        close(lock)
        expect(world.waited > 25 && world.waited < 35, "\(world.waited) s")
        expect(try world.slot.read() == base && world.versions.all().map(\.kind) == [.game])
    }

    test("many: four windows and the game, all at once") {
        let world = World(Folder().path, waits: true), first = try need(world.slot.read()), names = ["anna", "bert", "cleo", "dora"]
        let windows = names.map { apart(["window", world.root, $0]) }, game = apart(["game", world.root])
        for child in windows + [game] { expect(ended(child) == 0) }
        try world.slot.mend(world.versions)
        var edits: [(save: [UInt8], from: [UInt8], outcome: Slot.Outcome?)] = [], all = [fingerprint(first): first]
        for number in 1...60 { let save = World.save("game", number); all[fingerprint(save)] = save }
        let lines = try names.flatMap { String(decoding: try readFile(world.root + "/" + $0), as: UTF8.self).split(separator: "\n").map { $0.split(separator: " ").map(String.init) } }
        for line in lines { let save = World.save(line[0], Int(line[1])!); all[fingerprint(save)] = save }
        for line in lines { edits.append((World.save(line[0], Int(line[1])!), try need(all[line[2]]), line[3] == "saved" ? .saved : line[3] == "changedMeanwhile" ? .changedMeanwhile : nil)) }
        expect(edits.count == 100 && edits.contains { $0.outcome == .saved } && edits.contains { $0.outcome == .changedMeanwhile })
        let problems = world.problems(edits)
        expect(problems == [] && world.left == 0, "\(problems)")
    }
}

/// The parts of copies of this program.
func dies(_ root: String, at last: Int, _ game: [World.GameStep]) throws {
    let world = World(root, fresh: false), base = try need(world.slot.read())
    var step = 0, next = 0
    world.slot.before = { _ in
        if next < game.count { world.game(game[next]); next += 1 }
        if step == last { kill(getpid(), SIGKILL) }
        step += 1
    }
    _ = try world.slot.put(World.save("editor", 1), over: base, .edited, world.versions)
}

func window(_ root: String, _ name: String) throws {
    let world = World(root, fresh: false, waits: true), file = open(root + "/" + name, O_WRONLY | O_CREAT, 0o644)
    world.slot.before = { if $0 == "rest" { while world.hasJustOpened { usleep(100) } } }
    var time = 0
    while time < 25 {
        guard let base = try? world.slot.read(), (try? Save(file: base, aes)) != nil else { usleep(200); continue }
        time += 1
        let mine = World.save(name, time), outcome = try? world.slot.put(mine, over: base, .edited, world.versions)
        let line = Array("\(name) \(time) \(fingerprint(base)) \(outcome.map { "\($0)" } ?? "nothing")\n".utf8)
        write(file, line, line.count)
    }
}

func game(_ root: String) {
    let world = World(root, fresh: false, waits: true)
    var dice = Dice(11)
    for _ in 0..<60 {
        usleep(UInt32.random(in: 0...8000, using: &dice))
        switch Int.random(in: 0...2, using: &dice) {
        case 0: world.game(.replaces)
        case 1: world.game(.moves); usleep(300); world.game(.moved)
        default: world.game(.opens); usleep(UInt32.random(in: 0...1000, using: &dice)); world.game(.empties); usleep(300); world.game(.writes)
        }
    }
}

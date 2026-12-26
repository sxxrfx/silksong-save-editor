import Core
import Darwin
import Files
import Foundation
import MadeUp
import Testing

final class Folder {
    let path: String
    init() {
        var name = Array((getenv("TMPDIR").map { String(cString: $0) } ?? "/tmp/").appending("silksong-XXXXXX").utf8CString)
        path = String(cString: mkdtemp(&name))
    }
    deinit { removefile(path, nil, removefile_flags_t(REMOVEFILE_RECURSIVE)) }
}

let gameRuns: [[World.GameStep]] = [
    [.replaces], [.moves, .moved], [.empties, .writes], [.moves, .dies], [.empties, .dies],
    [.replaces, .replaces], [.replaces, .empties, .writes], [.empties, .writes, .moves, .moved], [.empties, .dies, .replaces],
    [.opens, .empties, .writes], [.opens, .dies, .replaces], [.opens, .empties, .dies], [.opens, .empties, .writes, .replaces],
]

@Suite struct SavingWhileTheGameSaves {
    @Test func aQuietSave() throws {
        let folder = Folder(), world = World(folder.path + "/w"), base = try world.slot.read()!, mine = World.save("editor", 1)
        chmod(world.slot.path, 0o600)
        #expect(try world.slot.put(mine, over: base, .edited, note: "Rosaries", world.versions) == .saved)
        #expect(try world.slot.read() == mine)
        #expect(world.versions.all().map(\.kind) == [.game, .edited])
        #expect(try world.versions.read(world.versions.all()[0]) == base)
        #expect(world.versions.note(world.versions.all()[1]) == "Rosaries")
        #expect(world.left == 0)
        var info = stat()
        stat(world.slot.path, &info)
        #expect(info.st_mode & 0o777 == 0o600)
    }

    @Test func theSameSaveAgain() throws {
        let folder = Folder(), world = World(folder.path + "/w"), base = try world.slot.read()!, other = World.save("editor", 1)
        #expect(try world.slot.put(base, over: base, .file, world.versions) == .saved)
        #expect(world.versions.all().map(\.kind) == [.game] && world.left == 0)
        world.game(.replaces)
        let newer = try world.slot.read()!
        #expect(try world.slot.put(base, over: base, .file, world.versions) == .changedMeanwhile)
        #expect(try world.slot.put(other, over: newer, .edited, world.versions) == .saved)
    }

    /// A wrong clock on another computer, a disk in another time zone, or a file that lost its date.
    @Test(arguments: [5.5 * 3600, 3, -1e9 * 3, -3600]) func aSaveWithAWrongDate(ahead: Double) throws {
        let folder = Folder(), world = World(folder.path + "/w"), good = try world.slot.read()!, mine = World.save("editor", 1)
        func date() { let time = timeval(tv_sec: Int(now() + ahead), tv_usec: 0); utimes(world.slot.path, [time, time]) }
        try world.versions.keep(World.save("game", 9), .game, time: now() - 60)
        date()
        #expect(try world.slot.put(mine, over: good, .edited, world.versions) == .saved)
        #expect(try world.slot.put(World.save("editor", 2), over: mine, .edited, world.versions) == .saved)
        #expect(try world.versions.all().map { try world.versions.read($0) } == [World.save("game", 9), good, mine, World.save("editor", 2)])
        world.game(.empties)
        world.game(.dies)
        date()
        let broken = try world.slot.read()!, start = now()
        world.slot.patience = 5
        #expect(try world.slot.put(good, over: broken, .wentBack, world.versions) == .saved)
        #expect(now() - start < 9 && world.left == 0)
    }

    @Test func anEmptySlot() throws {
        let folder = Folder(), world = World(folder.path + "/w"), other = World.save("game", 0), mine = World.save("editor", 1)
        unlink(world.slot.path)
        #expect(try world.slot.read() == nil)
        #expect(try world.slot.put(mine, over: nil, .file, world.versions) == .saved)
        #expect(try world.slot.read() == mine)
        #expect(try world.slot.put(other, over: nil, .file, world.versions) == .changedMeanwhile)
        #expect(try world.slot.read() == mine)
    }

    /// An empty slot isn't what the user was looking at.
    @Test func theSlotIsGoneWhenTheEditGoesIn() throws {
        let folder = Folder(), world = World(folder.path + "/w"), base = try world.slot.read()!, mine = World.save("editor", 1)
        world.slot.before = { if $0 == "swap", world.can(.moves) { world.game(.moves); world.game(.dies) } }
        #expect(try world.slot.put(mine, over: base, .edited, world.versions) == .changedMeanwhile)
        #expect(try world.slot.read() == nil)
        #expect(world.left == 0 && world.versions.all().last?.kind == .notUsed)
        #expect(try world.slot.put(mine, over: nil, .edited, world.versions) == .saved)
    }

    @Test func theGameWritesOverABrokenSave() throws {
        let folder = Folder(), world = World(folder.path + "/w"), good = try world.slot.read()!
        world.game(.empties)
        world.game(.dies)
        let broken = try world.slot.read()!
        world.game(.moves)
        rename(world.folder + "/user1.dat.bak1", world.slot.path)
        var looks = 0
        world.slot.before = { step in
            if step == "swap", world.can(.dies) { world.game(.dies); world.game(.empties) }
            if step == "look" { looks += 1 }
            if looks == 3, world.can(.writes) { world.game(.writes) }
        }
        #expect(try world.slot.put(good, over: broken, .wentBack, world.versions) == .changedMeanwhile)
        #expect(try world.slot.read() == World.save("game", 1))
        #expect(world.left == 0)
    }

    @Test func whatCantBeKeptStaysInTheFolder() throws {
        let folder = Folder(), world = World(folder.path + "/w"), base = try world.slot.read()!, mine = World.save("editor", 1)
        var swaps = 0
        world.slot.before = { step in
            if step == "swap", swaps < 2 { world.game(.replaces); swaps += 1 }
            if step == "keepOut" { chmod(world.versions.folder, 0o500) }
        }
        #expect(try world.slot.put(mine, over: base, .edited, world.versions) == .changedMeanwhile)
        #expect(try world.slot.read() == World.save("game", 2))
        #expect(world.left == 1)
        #expect(world.problems([(mine, base, .changedMeanwhile)]) == [])
        chmod(world.versions.folder, 0o755)
        world.slot.before = { _ in }
        try world.slot.mend(world.versions)
        #expect(world.left == 0)
        #expect(world.problems([(mine, base, .changedMeanwhile)]) == [])
        #expect(world.versions.has(fingerprint(World.save("game", 1))))
    }

    @Test func anotherWindowSavedFirst() throws {
        let folder = Folder(), world = World(folder.path + "/w"), base = try world.slot.read()!
        let first = World.save("editor", 1), second = World.save("editor", 2)
        #expect(try world.slot.put(first, over: base, .edited, world.versions) == .saved)
        #expect(try world.slot.put(second, over: base, .edited, world.versions) == .changedMeanwhile)
        #expect(try world.slot.read() == first)
        #expect(world.problems([(first, base, .saved), (second, base, .changedMeanwhile)]) == [])
        #expect(world.versions.all().last?.kind == .notUsed)
    }

    @Test(arguments: gameRuns, 1...3) func theGameSavesAtEveryStep(run: [World.GameStep], pace: Int) throws {
        for start in 0..<24 {
            let folder = Folder(), world = World(folder.path + "/w"), base = try world.slot.read()!, mine = World.save("editor", 1)
            var step = 0, next = 0, steps: [String] = []
            world.expect(run)
            world.slot.before = { name in
                #expect(world.isWholeNow())
                steps.append(name)
                if (step >= start && (step - start) % pace == 0) || (name == "rest" && world.hasJustOpened), next < run.count, world.can(run[next]) { world.game(run[next]); next += 1 }
                step += 1
            }
            let outcome = try world.slot.put(mine, over: base, .edited, world.versions)
            while next < run.count, world.can(run[next]) { world.game(run[next]); next += 1 }
            try world.slot.mend(world.versions)
            #expect(world.problems([(mine, base, outcome)]) == [], "\(run) from step \(start)")
            #expect(world.left == 0)
            for pair in zip(steps, steps.dropFirst()) { #expect(follows[pair.0]?.contains(pair.1) == true, "\(pair)") }
            if start >= step { break }
        }
    }

    /// Which step can come after which in `Saving.tla`. `name` is the second half of its Write.
    private let follows: [String: Set<String>] = [
        "lock": ["rest", "keepMine"], "keepMine": ["write"], "write": ["name"], "name": ["swap"], "swap": ["rest"],
        "rest": ["look"], "look": ["look", "keepOut", "drop", "swap", "turn"], "keepOut": ["drop"], "turn": ["swap"], "drop": ["keepMine", "lock"],
    ]
}

private func start(_ words: [String]) -> () -> (status: Int32, text: String) {
    var pipe: [Int32] = [0, 0], files: posix_spawn_file_actions_t?, child: pid_t = 0
    Darwin.pipe(&pipe)
    posix_spawn_file_actions_init(&files)
    posix_spawn_file_actions_adddup2(&files, pipe[1], 1)
    posix_spawn_file_actions_addclose(&files, pipe[0])
    let path = getenv("SAVER").map { String(cString: $0) } ?? ".build/release/saver"
    var arguments = ([path] + words).map { strdup($0) } + [nil]
    posix_spawn(&child, path, &files, nil, &arguments, environ)
    close(pipe[1])
    arguments.forEach { free($0) }
    return { [child, end = pipe[0]] in
        var text: [UInt8] = [], part = [UInt8](repeating: 0, count: 4096), status: Int32 = 0
        while case let count = read(end, &part, 4096), count > 0 { text += part[..<count] }
        close(end)
        waitpid(child, &status, 0)
        return (status, String(decoding: text, as: UTF8.self))
    }
}

@Suite struct Killed {
    @Test(arguments: [[]] + gameRuns) func atEveryStep(game: [World.GameStep]) throws {
        let folder = Folder()
        var kills = 0
        for dies in 0..<30 {
            var finished = true
            for (comes, mends) in (0...(game.isEmpty ? 0 : dies)).flatMap({ [($0, true), ($0, false)] }) {
                let world = World("\(folder.path)/\(dies)-\(comes)-\(mends)"), base = try world.slot.read()!, mine = World.save("editor", 1)
                let (status, text) = start(["die", world.root, "\(comes)", "\(dies)", game.map(\.rawValue).joined(separator: ",")])()
                let killed = status & 0x7F == SIGKILL
                #expect(killed != text.contains("finished"), "\(status) \(text)")
                finished = finished && !killed
                kills += killed ? 1 : 0
                #expect(world.isWholeNow())
                #expect(world.problems([(mine, base, killed ? nil : .saved)]).filter { $0 != "BeforeIsKept" || killed } == [], "killed at \(dies), game at \(comes)")
                // The pretend game was in the same process and died with it.
                world.slot.patience = 0.03
                if mends {
                    try world.slot.mend(world.versions)
                    #expect(world.left == 0)
                    #expect(world.problems([(mine, base, nil)]) == [], "after starting again, killed at \(dies), game at \(comes)")
                }
                // The next save has to work as if nothing had happened, also when it is the one that finds the leftovers.
                if let now = try world.slot.read() {
                    let next = World.save("editor", 2), outcome = try world.slot.put(next, over: now, .edited, world.versions)
                    #expect(outcome == .saved || !mends)
                    #expect(try world.slot.read() == next || outcome != .saved)
                    #expect(world.left == 0)
                    #expect(world.problems([(mine, base, nil), (next, now, outcome)]) == [], "the next save, killed at \(dies), game at \(comes)")
                }
            }
            if finished { break }
        }
        #expect(kills >= 8)
    }
}

@Suite struct ManyAtOnce {
    @Test(arguments: 0...8) func twoWindowsAtEveryStep(start: Int) throws {
        let folder = Folder(), world = World(folder.path + "/w"), base = try world.slot.read()!, group = DispatchGroup()
        let saves = [World.save("editor", 1), World.save("editor", 2)]
        nonisolated(unsafe) let second = world.slot, versions = world.versions
        nonisolated(unsafe) var other: Slot.Outcome?
        group.enter()
        var step = 0
        world.slot.before = { _ in
            if step == start {
                Thread.detachNewThread { [group] in
                    other = try? second.put(saves[1], over: base, .edited, versions)
                    group.leave()
                }
                _ = group.wait(timeout: .now() + 0.4)
            }
            step += 1
        }
        let first = try world.slot.put(saves[0], over: base, .edited, versions)
        group.wait()
        let outcomes = [first, other]
        #expect(outcomes.count { $0 == .saved } == 1 && outcomes.count { $0 == .changedMeanwhile } == 1, "\(outcomes)")
        #expect(try world.slot.read() == saves[outcomes[0] == .saved ? 0 : 1])
        #expect(world.problems(zip(saves, outcomes).map { ($0, base, $1) }) == [] && world.left == 0)
    }

    @Test func windowsAndTheGameTogether() throws {
        let folder = Folder(), world = World(folder.path + "/w"), first = try world.slot.read()!, root = world.root
        let ends = ["anna", "bert", "cleo", "dora"].map { start(["race", root, $0, "25"]) } + [start(["game", root, "60"])]
        let told = ends.map { $0().text }.joined()
        try world.slot.mend(world.versions)
        var edits: [(save: [UInt8], from: [UInt8], outcome: Slot.Outcome?)] = [], all = [fingerprint(first): first]
        for number in 1...60 { let save = World.save("game", number); all[fingerprint(save)] = save }
        let lines = told.split(separator: "\n").map { $0.split(separator: " ").map(String.init) }
        for line in lines { let save = World.save(line[0], Int(line[1])!); all[fingerprint(save)] = save }
        for line in lines {
            edits.append((World.save(line[0], Int(line[1])!), all[line[2]]!, line[3] == "saved" ? .saved : line[3] == "changedMeanwhile" ? .changedMeanwhile : nil))
        }
        #expect(edits.count == 100)
        #expect(edits.contains { $0.outcome == .saved })
        #expect(edits.contains { $0.outcome == .changedMeanwhile })
        #expect(world.problems(edits) == [])
        #expect(world.left == 0)
    }
}

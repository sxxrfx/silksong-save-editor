// Saves in a separate process, so the tests can kill it for real.
import Core
import Darwin
import Files
import MadeUp

let words = CommandLine.arguments
guard words.count > 2 else { fatalError("saver die|race|game|full|make FOLDER …") }
switch words[1] {
case "die":
    let world = World(words[2], fresh: false), base = try world.slot.read()!
    let comes = Int(words[3])!, dies = Int(words[4])!, game = words[5].split(separator: ",").map { World.GameStep(rawValue: String($0))! }
    var step = 0, next = 0
    world.expect(game)
    world.slot.before = {
        if step >= comes || ($0 == "rest" && world.hasJustOpened), next < game.count, world.can(game[next]) { world.game(game[next]); next += 1 }
        if step == dies { kill(getpid(), SIGKILL) }
        step += 1
    }
    _ = try world.slot.put(World.save("editor", 1), over: base, .edited, world.versions)
    while next < game.count, world.can(game[next]) { world.game(game[next]); next += 1 }
    print("finished")

case "race":
    let world = World(words[2], fresh: false), name = words[3]
    world.slot.before = { if $0 == "rest" { while world.hasJustOpened { usleep(100) } } }
    var time = 0
    while time < Int(words[4])! {
        guard let base = try? world.slot.read(), (try? Save(file: base, aes)) != nil else { usleep(200); continue }
        time += 1
        let mine = World.save(name, time), outcome = try? world.slot.put(mine, over: base, .edited, world.versions)
        print(name, time, fingerprint(base), outcome.map { "\($0)" } ?? "nothing")
        fflush(stdout)
    }

case "game":
    let world = World(words[2], fresh: false)
    var dice = Dice(UInt64(getpid()))
    for _ in 0..<Int(words[3])! {
        usleep(UInt32.random(in: 0...8000, using: &dice))
        switch Int.random(in: 0...2, using: &dice) {
        case 0: world.game(.replaces)
        case 1: world.game(.moves); usleep(300); world.game(.moved)
        default: world.game(.opens); usleep(UInt32.random(in: 0...1000, using: &dice)); world.game(.empties); usleep(300); world.game(.writes)
        }
    }

case "full":
    var tried = 0, refused: [String: Int] = [:], stuck = 0, wrong = 0
    let runs: [([World.GameStep], pace: Int)] = [([], 1), ([.replaces], 1), ([.moves, .moved], 1), ([.replaces, .replaces], 1), ([.replaces, .replaces], 3)]
    /// One large file, and then small ones up to the last byte: APFS gives the room of small files back at once.
    let large = [UInt8](repeating: 7, count: 65536), part = 12
    let filler = open(words[2] + "/filler", O_WRONLY | O_CREAT, 0o644)
    for _ in 0..<346 { write(filler, large, large.count) }
    _ = fcntl(filler, F_FULLFSYNC)
    func small(_ i: Int) -> String { "\(words[2])/small\(i)" }
    func leave(_ room: Int) -> Bool {
        for i in 0... {
            let file = open(small(i), O_WRONLY | O_CREAT, 0o644), count = file < 0 ? 0 : write(file, large, part * 1024)
            let fits = file >= 0 && count == part * 1024
            close(file)
            if fits { continue }
            unlink(small(i))
            let free = min(i, room / part)
            for j in 0..<free { unlink(small(j)) }
            return free * part == room
        }
        return false
    }
    func clear() { for name in names(in: words[2]) where name.hasPrefix("small") { unlink(words[2] + "/" + name) } }
    func look(_ world: World, _ edit: (save: [UInt8], from: [UInt8], outcome: Slot.Outcome?), _ when: String) {
        for problem in world.problems([edit]) {
            wrong += 1
            print("\(problem) \(when)")
        }
    }
    setvbuf(stdout, nil, _IOLBF, 0)
    for room in stride(from: 0, through: 360, by: 24) {
        for (run, pace) in runs {
            for comes in run.isEmpty ? 0...0 : 0...9 {
                let name = "\(room) KB free, the game \(run.map(\.rawValue)) from step \(comes), \(pace) apart", notes = "\(words[3])/\(tried)"
                let world = World(words[2] + "/try", size: 60_000, notes: notes), base = try world.slot.read()!
                let mine = World.save("editor", 1, 60_000)
                try world.versions.keep(base, .game, time: 1)
                guard leave(room) else { fatalError("There is no way to leave \(room) KB") }
                var step = 0, next = 0, at = ""
                world.slot.before = {
                    at = $0
                    if step >= comes, (step - comes) % pace == 0, next < run.count, world.can(run[next]), world.game(run[next]) { next += 1 }
                    step += 1
                }
                var outcome: Slot.Outcome?
                do { outcome = try world.slot.put(mine, over: base, .edited, world.versions) } catch let trouble as Trouble {
                    refused[at, default: 0] += 1
                    if trouble.code != ENOSPC { wrong += 1; print("\(trouble) with \(name)") }
                }
                tried += 1
                stuck += world.left
                look(world, (mine, base, outcome), "with \(name)")
                world.slot.before = { _ in }
                clear()
                try world.slot.mend(world.versions)
                look(world, (mine, base, outcome), "once there was room again, with \(name)")
                if world.left > 0 { wrong += 1; print("Something is left over with \(name)") }
                removefile(world.root, nil, removefile_flags_t(REMOVEFILE_RECURSIVE))
                unlink(notes)
            }
        }
    }
    print("\(tried) saves. The disk was too full for \(refused.values.reduce(0, +)) of them:", refused.map { "\($1) at \($0)" }.sorted().joined(separator: ", "))
    print("\(stuck) had to be finished once there was room.", wrong == 0 ? "Every promise held." : "\(wrong) broken promises.")
    exit(wrong == 0 && !refused.isEmpty ? 0 : 1)

case "make":
    guard let book = readBook(words[3]) else { fatalError("No book at \(words[3])") }
    let folder = words[2].hasPrefix("/") ? words[2] : String(cString: getcwd(nil, 0)) + "/" + words[2]
    try makeFolder(folder)
    func make(_ name: String, _ slot: Int, _ progress: Double, hoursAgo: Double) {
        let path = "\(folder)/\(name)", file = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        guard file >= 0 else { fatalError("Can't write \(path)") }
        let bytes = Container.close(MadeUp.save(book, progress: progress, seed: UInt64(slot)), wrapped: true, aes)
        _ = bytes.withUnsafeBytes { write(file, $0.baseAddress, bytes.count) }
        close(file)
        let time = timeval(tv_sec: Darwin.time(nil) - Int(hoursAgo * 3600), tv_usec: 0)
        utimes(path, [time, time])
    }
    for (n, progress) in [0.04, 0.12, 0.2, 0.31, 0.38, 0.46, 0.55, 0.59].enumerated() {
        make("user1.dat.bak\(n)", 1, progress, hoursAgo: 400 / Double(n + 1) - 40)
    }
    make("user1.dat", 1, 0.62, hoursAgo: 2)
    make("user2.dat", 2, 0.3, hoursAgo: 60)
    make("user3.dat", 3, 0.02, hoursAgo: 500)

default: fatalError("saver die|race|game|full|make FOLDER …")
}

import Core
import Darwin
import Files

/// Saves on a small disk that is really full: every room from none to plenty, with the game at every step.
/// It takes one room of every `parts`, because each disk has its own copy of this.
func full(disk: String, notes: String, part: Int, of parts: Int) throws -> Bool {
    var tried = 0, refused: [String: Int] = [:], stuck = 0, wrong = 0
    let runs: [([World.GameStep], pace: Int)] = [([], 1), ([.replaces], 1), ([.moves, .moved], 1), ([.replaces, .replaces], 1), ([.replaces, .replaces], 3)]
    // One large file, and then small ones up to the last byte: APFS gives the room of small files back at once.
    let large = [UInt8](repeating: 7, count: 65536), small = 12
    let filler = open(disk + "/filler", O_WRONLY | O_CREAT, 0o644)
    for _ in 0..<346 { write(filler, large, large.count) }
    _ = fcntl(filler, F_FULLFSYNC)
    func name(_ i: Int) -> String { "\(disk)/small\(i)" }
    func leave(_ room: Int) -> Bool {
        for i in 0... {
            let file = open(name(i), O_WRONLY | O_CREAT, 0o644), count = file < 0 ? 0 : write(file, large, small * 1024)
            let fits = file >= 0 && count == small * 1024
            close(file)
            if fits { continue }
            unlink(name(i))
            let free = min(i, room / small)
            for j in 0..<free { unlink(name(j)) }
            return free * small == room
        }
        return false
    }
    func clear() { for name in names(in: disk) where name.hasPrefix("small") { unlink(disk + "/" + name) } }
    func look(_ world: World, _ edit: (save: [UInt8], from: [UInt8], outcome: Slot.Outcome?), _ when: String) {
        for problem in world.problems([edit]) {
            wrong += 1
            print("\(problem) \(when)")
        }
    }
    for room in stride(from: part * 24, through: 360, by: parts * 24) {
        for (run, pace) in runs {
            for comes in run.isEmpty ? 0...0 : 0...9 {
                let name = "\(room) KB free, the game \(run.map(\.rawValue)) from step \(comes), \(pace) apart", notes = "\(notes)/\(tried)"
                let world = World(disk + "/try", size: 60_000, notes: notes), base = try need(world.slot.read())
                let mine = World.save("editor", 1, 60_000)
                try world.versions.keep(base, .game, time: 1)
                guard leave(room) else { print("There is no way to leave \(room) KB"); return false }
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
    return wrong == 0 && tried > 0
}

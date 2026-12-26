import Core
import Darwin
import Files

/// The game's steps have the names they have in `Saving.tla`.
public final class World {
    public enum GameStep: String, CaseIterable, Sendable {
        case replaces, moves, moved, opens, empties, writes, dies
    }

    public let root: String, folder: String, versions: Versions
    public var slot: Slot
    private let size: Int, notes: String
    private var file: Int32 = -1
    private var log: Int32

    /// A test that fills the disk keeps `notes` on another one.
    public init(_ root: String, size: Int = 300, fresh: Bool = true, notes: String? = nil) {
        self.root = root
        self.size = size
        folder = root + "/saves"
        versions = Versions(root + "/versions")
        if fresh {
            mkdir(root, 0o755)
            mkdir(folder, 0o755)
        }
        self.notes = notes ?? root + "/log"
        log = open(self.notes, O_RDWR | O_CREAT | O_APPEND, 0o644)
        slot = Slot(folder + "/user1.dat")
        slot.rest = 0
        if fresh { put(folder + "/user1.dat", World.save("game", 0, size)) }
    }

    deinit { close(log) }

    public static func save(_ who: String, _ number: Int, _ size: Int = 300) -> [UInt8] {
        var dice = Dice(UInt64(number) &+ 77), pad = ""
        while pad.utf8.count < size { pad += String(dice.next(), radix: 36) }
        let text = "{\"playerData\":{\"silkMax\":9,\"geo\":\(number),\"who\":\"\(who)\",\"pad\":\"\(pad)\"},\"sceneData\":{}}"
        return Container.close(Array(text.utf8), wrapped: true, aes)
    }

    @discardableResult
    private func put(_ path: String, _ bytes: [UInt8]) -> Bool {
        let file = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        defer { close(file) }
        return bytes.withUnsafeBytes { Darwin.write(file, $0.baseAddress, bytes.count) } == bytes.count && fsync(file) == 0
    }

    /// Only a game that dies halfway is worth giving up on early. Otherwise a busy Mac could look like a dead game.
    public func expect(_ run: [GameStep]) { if run.contains(.dies) { slot.patience = 0.03 } }

    private var lines: [(step: GameStep, gone: String?)] {
        String(decoding: (try? readAll(notes)) ?? [], as: UTF8.self).split(separator: "\n").compactMap {
            let words = $0.split(separator: " ").map(String.init)
            return GameStep(rawValue: words[0]).map { ($0, words.count > 1 ? words[1] : nil) }
        }
    }

    private var steps: [GameStep] { lines.map(\.step) }

    /// `Slot.rest` is longer than this lasts. A test has to see to it.
    public var hasJustOpened: Bool { steps.last == .opens }

    private var saves: Int { steps.filter { [.replaces, .moved, .writes].contains($0) }.count }

    public func can(_ step: GameStep) -> Bool {
        let last = steps.last
        return switch step {
        case .replaces, .moves, .opens: last != .moves && last != .opens && last != .empties && (step == .replaces || access(slot.path, F_OK) == 0)
        case .moved: last == .moves
        case .empties: last == .opens || (last != .moves && last != .empties && access(slot.path, F_OK) == 0)
        case .writes: last == .empties && file >= 0
        case .dies: last == .moves || last == .opens || last == .empties
        }
    }

    @discardableResult
    public func game(_ step: GameStep) -> Bool {
        let next = World.save("game", saves + 1, size), new = folder + "/user1.dat.new", old = folder + "/user1.dat.bak1"
        var gone: [UInt8]?
        switch step {
        case .replaces, .moved:
            // Swapped, to know for certain what the game replaced.
            guard put(new, next), takesItsPlace(new) else {
                unlink(new)
                return false
            }
            gone = try? readAll(new)
            unlink(new)
        case .moves:
            guard rename(slot.path, old) == 0 else { return false }
            gone = try? readAll(old)
        case .opens:
            // Written down before it happens, so that a window that sees nothing here can't have a file that the game has open.
            defer { file = open(slot.path, O_RDWR) }
            return write(step, gone: nil)
        case .empties:
            if file < 0 { file = open(slot.path, O_RDWR) }
            var bytes = [UInt8](repeating: 0, count: 1 << 20)
            gone = Array(bytes[..<max(0, read(file, &bytes, bytes.count))])
            ftruncate(file, 0)
            lseek(file, 0, SEEK_SET)
            // Half of it is there already, as after a first write.
            _ = next.withUnsafeBytes { Darwin.write(file, $0.baseAddress, next.count / 2) }
        case .writes:
            _ = next.withUnsafeBytes { Darwin.pwrite(file, $0.baseAddress, next.count, 0) }
            close(file)
            file = -1
        case .dies:
            if file >= 0 { close(file) }
            file = -1
        }
        return write(step, gone: gone)
    }

    private func takesItsPlace(_ new: String) -> Bool {
        while renamex_np(new, slot.path, UInt32(RENAME_SWAP)) != 0 {
            guard errno == ENOENT else { return false }
            if renamex_np(new, slot.path, UInt32(RENAME_EXCL)) == 0 { return true }
            guard errno == EEXIST else { return false }
        }
        return true
    }

    private func write(_ step: GameStep, gone: [UInt8]?) -> Bool {
        let line = Array("\(step.rawValue) \(gone.map(fingerprint) ?? "")\n".utf8)
        return line.withUnsafeBytes { Darwin.write(log, $0.baseAddress, line.count) } == line.count
    }

    /// The game's newest save, unless the game itself has put it away or written over it.
    private var last: [UInt8]? {
        var number: Int? = 0, count = 0
        for (step, gone) in lines {
            switch step {
            case .replaces, .moved, .writes:
                count += 1
                number = count
            case .moves, .empties: if gone == number.map({ fingerprint(World.save("game", $0, size)) }) { number = nil }
            case .opens, .dies: break
            }
        }
        return number.map { World.save("game", $0, size) }
    }

    private func isWhole(_ bytes: [UInt8]) -> Bool { (try? Save(file: bytes, aes)) != nil }

    private var beside: [String] { names(in: folder).filter { $0.hasPrefix(".user1.dat.") && !$0.hasSuffix(".part") } }

    /// Only the game can leave the slot half written or empty, never an editor.
    public func isWholeNow() -> Bool {
        if let bytes = try? readAll(slot.path), isWhole(bytes) { return true }
        return steps.contains(.empties) || steps.last == .moves || steps.last == .dies
    }

    public func problems(_ edits: [(save: [UInt8], from: [UInt8], outcome: Slot.Outcome?)]) -> [String] {
        var wrong: [String] = []
        let now = try? readAll(slot.path)
        if !isWholeNow() { wrong.append("AlwaysWhole") }
        let kept = Set(versions.all().filter { (try? versions.read($0)) != nil }.map(\.print))
        for edit in edits where edit.outcome == .saved && !(kept.contains(fingerprint(edit.from)) && kept.contains(fingerprint(edit.save))) {
            wrong.append("BeforeIsKept")
        }
        let gone = Set(lines.compactMap(\.gone)), here = Set(beside.compactMap { try? fingerprint(readAll(folder + "/" + $0)) } + [now.map(fingerprint) ?? ""])
        for number in 0...saves {
            let print = fingerprint(World.save("game", number, size))
            if !gone.contains(print), !kept.contains(print), !here.contains(print) { wrong.append("NothingDropped") }
        }
        if let last {
            let print = fingerprint(last), left = beside.compactMap { try? fingerprint(readAll(folder + "/" + $0)) }
            if !kept.contains(print), now != last, !left.contains(print) { wrong.append("GameIsKept") }
            if beside.isEmpty, let now, isWhole(now) {
                var seen = now
                while let edit = edits.first(where: { $0.save == seen }) { seen = edit.from }
                // Only the game leaves a broken save, so whoever saw one saw its newest word.
                if seen != last, isWhole(seen) { wrong.append("GameIsSeen") }
            }
        }
        return wrong
    }

    public var left: Int { beside.count }
}

private func readAll(_ path: String) throws -> [UInt8] { try Files.readFile(path) }

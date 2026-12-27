import Core
import Darwin

/// The only code that writes to the game's save files. It swaps two whole files and looks at what comes out before that goes away.
/// If it isn't exactly what the user was looking at, the game or another window was there in the meantime, and it goes back.
/// The steps and their order are checked in `.claude/skills/verify-saving/Saving.tla`. Change both together.
public struct Slot {
    public enum Outcome: Equatable { case saved, changedMeanwhile }

    public let folder: String, name: String
    public var path: String { folder + "/" + name }
    public var patience = 10.0
    /// The game may have opened a save just before it came out of the slot, and macOS still lets it empty and write that file.
    /// So a save rests this long before anybody decides what it is. Zero is enough when Silksong is closed.
    public var rest = 1.0
    public var time = Time()
    /// Tests use this to stop, or to let the game in, right before a step.
    public var before: (String) throws -> Void = { _ in }

    /// Follows links, so that the real file is the one that gets swapped.
    public init(_ path: String) {
        let whole = real(path) ?? path
        let slash = whole.lastIndex(of: "/") ?? whole.startIndex
        let folder = String(whole[..<slash])
        self.folder = real(folder.isEmpty ? "/" : folder) ?? folder
        name = String(whole[whole.index(after: slash)...])
    }

    public func read() throws -> [UInt8]? {
        do { return try readFile(path) } catch let trouble as Trouble where trouble.code == ENOENT { return nil }
    }

    public func put(_ new: [UInt8], over old: [UInt8]?, _ kind: Version.Kind, note: String = "",
                    _ versions: Versions) throws -> Outcome {
        if let old { try versions.keep(old, .game, time: written(path) ?? now()) }
        if new == old { return try read() == new ? .saved : .changedMeanwhile }
        return try locked {
            if let left = beside() {
                _ = try settle(versions)
                if beside() != nil { throw Trouble(left.path, code: ENOSPC) }
            }
            try before("keepMine")
            let mine = try versions.keep(new, kind, time: now(), note: note)
            var outcome = Outcome.changedMeanwhile
            defer { if outcome != .saved { try? versions.markNotUsed(mine) } }
            let file = Beside(folder: folder, slot: name, isNew: true, goesIn: fingerprint(new), comesOut: old.map(fingerprint) ?? Slot.nothing)
            try before("write")
            try write(new, to: file)
            do {
                try exchange(file)
            } catch let trouble as Trouble {
                unlink(file.path)
                throw trouble
            }
            outcome = try settle(versions)
            return outcome
        }
    }

    public func mend(_ versions: Versions) throws {
        guard beside() != nil else { return }
        try locked { _ = try settle(versions) }
    }

    /// A crash or a full disk stopped a save. `mend` or the next save goes on with it.
    public var isUnfinished: Bool { beside() != nil }

    /// The editor's own file next to the slot. Its name says what goes in and what should come out.
    private struct Beside {
        let folder: String, slot: String, isNew: Bool, goesIn: String, comesOut: String
        var path: String { "\(folder)/.\(slot).\(isNew ? "new" : "back").\(goesIn).\(comesOut)" }
    }

    private static let nothing = "none"

    private func beside() -> Beside? {
        for name in names(in: folder) where name.hasPrefix(".\(self.name).") {
            let parts = name.dropFirst(self.name.count + 2).split(separator: ".")
            if parts.count == 3, parts[0] == "new" || parts[0] == "back" {
                return Beside(folder: folder, slot: self.name, isNew: parts[0] == "new", goesIn: String(parts[1]), comesOut: String(parts[2]))
            }
        }
        return nil
    }

    private func locked<T>(_ work: () throws -> T) throws -> T {
        try before("lock")
        let lock = try check(open(folder, O_RDONLY), folder)
        defer { close(lock) }
        var tries = 0
        while flock(lock, LOCK_EX | LOCK_NB) < 0 {
            tries += 1
            guard errno == EWOULDBLOCK, tries < 1500 else { throw Trouble(folder) }
            time.pause(0.02)
        }
        return try work()
    }

    private func write(_ new: [UInt8], to file: Beside) throws {
        var info = stat()
        let mode = stat(path, &info) == 0 ? info.st_mode & 0o777 : 0o644
        let part = "\(folder)/.\(name).part"
        try writeFile(part, new, mode: mode)
        try before("name")
        try check(rename(part, file.path), file.path)
    }

    private func exchange(_ file: Beside) throws {
        try before("swap")
        while renamex_np(file.path, path, UInt32(RENAME_SWAP)) < 0 {
            guard errno == ENOENT else { throw Trouble(path) }
            // The slot is empty. When the user was looking at a save, that is news from the game: the edit stays out.
            if file.isNew, file.comesOut != Slot.nothing { return }
            if renamex_np(file.path, path, UInt32(RENAME_EXCL)) == 0 { return }
            guard errno == EEXIST else { throw Trouble(path) }
        }
    }

    private func settle(_ versions: Versions) throws -> Outcome {
        var outcome = Outcome.saved, rested = false
        while let file = beside() {
            if !rested {
                try before("rest")
                time.pause(rest)
                rested = true
            }
            try before("look")
            let bytes = try readFile(file.path), print = fingerprint(bytes)
            if print == file.goesIn {
                if file.isNew { try drop(file, print, versions); return .changedMeanwhile }
                try exchange(file)
                rested = false
                continue
            }
            // While the game is writing it, nobody can say what it will be. A date in the future is a wrong one, so it isn't waited for.
            if (try? Save(file: bytes, aes)) == nil, abs(time.now() - (written(file.path) ?? 0)) < patience {
                time.pause(0.01)
                continue
            }
            if print == file.comesOut {
                try before("keepOut")
                _ = try? versions.keep(bytes, .game, time: written(file.path) ?? now())
                try drop(file, print, versions)
                return outcome
            }
            outcome = .changedMeanwhile
            try before("turn")
            let back = Beside(folder: folder, slot: name, isNew: false, goesIn: print, comesOut: file.goesIn)
            try check(rename(file.path, back.path), back.path)
            try exchange(back)
            rested = false
        }
        return outcome
    }

    /// Never removes a save that isn't kept. It stays there for the next start instead.
    private func drop(_ file: Beside, _ print: String, _ versions: Versions) throws {
        try before("drop")
        if versions.has(print) { unlink(file.path) }
    }
}

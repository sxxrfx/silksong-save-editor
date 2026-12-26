import Core
import Darwin

public struct Version: Equatable, Sendable {
    public enum Kind: Character, Sendable {
        case game = "g", gameCopy = "k", edited = "e", wentBack = "b", file = "f", notUsed = "u"
    }

    public let time: Double, kind: Kind, print: String, name: String

    var file: String {
        let milliseconds = String(Int(time * 1000)), end = name.isEmpty ? "" : "-" + escape(name)
        return "\(String(repeating: "0", count: max(0, 13 - milliseconds.count)))\(milliseconds)-\(kind.rawValue)-\(print)\(end).save"
    }

    init(time: Double, kind: Kind, print: String, name: String = "") {
        self.time = (time * 1000).rounded(.down) / 1000
        self.kind = kind
        self.print = print
        self.name = name
    }

    init?(file: String) {
        guard file.hasSuffix(".save") else { return nil }
        let parts = file.dropLast(5).split(separator: "-", maxSplits: 3)
        guard parts.count >= 3, let time = Double(parts[0]), let letter = parts[1].first, let kind = Kind(rawValue: letter) else { return nil }
        self.init(time: time / 1000, kind: kind, print: String(parts[2]), name: parts.count > 3 ? unescape(parts[3]) : "")
    }
}

/// A file name can't hold a slash, and `%` marks what was replaced.
private func escape(_ name: String) -> String {
    name.map { $0 == "/" ? "%2F" : $0 == "%" ? "%25" : $0.asciiValue.map { $0 < 32 } == true ? " " : String($0) }.joined()
}

private func unescape(_ name: Substring) -> String {
    var out = "", rest = name
    while let first = rest.first {
        if rest.hasPrefix("%2F") { out += "/"; rest = rest.dropFirst(3) }
        else if rest.hasPrefix("%25") { out += "%"; rest = rest.dropFirst(3) }
        else { out.append(first); rest = rest.dropFirst() }
    }
    return out
}

/// A version's file is never changed after it is written.
public struct Versions: Sendable {
    public let folder: String

    public init(_ folder: String) { self.folder = folder }

    public func all() -> [Version] {
        names(in: folder).compactMap(Version.init(file:)).sorted { ($0.time, $0.file) < ($1.time, $1.file) }
    }

    public func has(_ print: String) -> Bool { all().contains { $0.print == print } }

    /// What the game wrote is kept once. What the user did is a step of its own every time.
    @discardableResult
    public func keep(_ bytes: [UInt8], _ kind: Version.Kind, time: Double, note: String = "") throws -> Version {
        let print = fingerprint(bytes), all = all()
        if let old = all.last(where: { $0.print == print }), kind == .game || kind == .gameCopy { return old }
        var time = min(max(time, 0), now())
        // A file can have a wrong date. What was in the slot later still comes later. Only the game's own copies are older.
        if kind != .gameCopy, let last = all.last { time = max(time, last.time + 0.0015) }
        let version = Version(time: time, kind: kind, print: print)
        try replaceFile(path(version), pack(bytes, note))
        return version
    }

    /// The JSON packs ten times smaller than the file it came from.
    private func pack(_ bytes: [UInt8], _ note: String) -> [UInt8] {
        var form = "raw", data = bytes
        if let (text, wrapped) = try? Container.open(bytes, aes), wrapped, Container.close(text, wrapped: true, aes) == bytes {
            (form, data) = ("dat", text)
        }
        return Array("\(form) \(data.count) \(note.filter { $0 != "\n" })\n".utf8) + (compress(data) ?? [])
    }

    private func open(_ version: Version) throws -> (form: Substring, size: Int, note: String, data: ArraySlice<UInt8>) {
        let file = try readFile(path(version))
        guard let line = file.firstIndex(of: 10) else { throw Trouble(path(version), code: EILSEQ) }
        let words = String(decoding: file[..<line], as: UTF8.self).split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false)
        guard words.count == 3, let size = Int(words[1]) else { throw Trouble(path(version), code: EILSEQ) }
        return (words[0], size, String(words[2]), file[(line + 1)...])
    }

    /// The file as it was, byte for byte.
    public func read(_ version: Version) throws -> [UInt8] {
        let (form, size, _, data) = try open(version)
        guard let bytes = decompress(data, size: size) else { throw Trouble(path(version), code: EILSEQ) }
        let whole = form == "dat" ? Container.close(bytes, wrapped: true, aes) : bytes
        guard fingerprint(whole) == version.print else { throw Trouble(path(version), code: EILSEQ) }
        return whole
    }

    public func note(_ version: Version) -> String { (try? open(version).note) ?? "" }

    @discardableResult
    public func rename(_ version: Version, to name: String) throws -> Version {
        var name = name
        while escape(name).utf8.count > 180 { name.removeLast() }
        return try replace(version, with: Version(time: version.time, kind: version.kind, print: version.print, name: name))
    }

    func markNotUsed(_ version: Version) throws {
        try replace(version, with: Version(time: version.time, kind: .notUsed, print: version.print, name: version.name))
    }

    @discardableResult
    private func replace(_ version: Version, with other: Version) throws -> Version {
        try check(Darwin.rename(path(version), path(other)), path(version))
        return other
    }

    /// Lets old versions go, but never one with a name, the ten newest, or `current`.
    public func trim(keeping count: Int?, days: Int?, current: String) {
        let all = all()
        for (i, version) in all.enumerated() where i < all.count - 10 && version.name.isEmpty && version.print != current {
            if let count, all.count - i > count { unlink(path(version)) }
            if let days, now() - version.time > Double(days) * 86400 { unlink(path(version)) }
        }
    }

    private func path(_ version: Version) -> String { folder + "/" + version.file }
}

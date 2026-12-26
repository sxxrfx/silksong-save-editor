import Core
import Darwin
import Dispatch

public struct Saves: Sendable {
    public let folder: String, data: String

    public init?(_ chosen: String?, data: String) {
        let root = chosen ?? Saves.home + "/Library/Application Support/unity.Team-Cherry.Silksong"
        guard let root = real(root) else { return nil }
        let folders = [root] + names(in: root).sorted().map { root + "/" + $0 }
        let found = folders.compactMap { folder in
            (1...4).compactMap { written("\(folder)/user\($0).dat") }.max().map { (folder, $0) }
        }
        guard let best = found.max(by: { $0.1 < $1.1 })?.0 ?? (chosen == nil ? nil : root) else { return nil }
        folder = best
        self.data = data
    }

    public static let home = getenv("HOME").map { String(cString: $0) } ?? "/"

    public func slot(_ number: Int) -> Slot { Slot("\(folder)/user\(number).dat") }

    public func versions(_ number: Int) -> Versions {
        let name = folder.split(separator: "/").last.map(String.init) ?? "saves"
        return Versions("\(data)/Versions/\(name)-\(fingerprint(Array(folder.utf8)).prefix(8))/slot \(number)")
    }

    /// The game keeps copies itself: a `.bak` file for each update, and restore points.
    public func bringIn(_ number: Int) {
        let versions = versions(number)
        for name in names(in: folder) where name.hasPrefix("user\(number).dat.bak") || name.hasPrefix("user\(number)_") {
            bring("\(folder)/\(name)", into: versions) { $0 }
        }
        let points = "\(folder)/Restore_Points\(number)"
        for name in names(in: points) where name.hasSuffix(".dat") {
            bring("\(points)/\(name)", into: versions, Saves.insideRestorePoint)
        }
    }

    private func bring(_ path: String, into versions: Versions, _ inside: ([UInt8]) -> [UInt8]?) {
        guard let file = try? readFile(path), let bytes = inside(file), (try? Save(file: bytes, aes)) != nil else { return }
        _ = try? versions.keep(bytes, .gameCopy, time: written(path) ?? now())
    }

    /// A restore point is a save in Base64 inside another save-like file.
    public static func insideRestorePoint(_ file: [UInt8]) -> [UInt8]? {
        guard let text = try? Container.open(file, aes).text else { return nil }
        return restorePoint(text)
    }
}

public final class Watch {
    private var sources: [DispatchSourceFileSystemObject] = []
    private let path: String, folder: String
    private let changed: () -> Void

    public init(_ slot: Slot, _ changed: @escaping () -> Void) {
        path = slot.path
        folder = slot.folder
        self.changed = changed
        start()
    }

    private func start() {
        for path in [folder, path] {
            let file = open(path, O_EVTONLY)
            guard file >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: [.write, .extend, .rename, .delete], queue: .main)
            source.setEventHandler { [weak self] in self?.again() }
            source.setCancelHandler { close(file) }
            source.resume()
            sources.append(source)
        }
    }

    /// The file may be another one now, so watch again.
    private func again() {
        stop()
        start()
        changed()
    }

    public func stop() {
        sources.forEach { $0.cancel() }
        sources = []
    }

    deinit { stop() }
}

public enum Game {
    public static func running() -> pid_t? {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return pids.prefix(max(0, count)).first { proc_pidpath($0, &path, UInt32(path.count)) > 0 && strstr(path, "Hollow Knight Silksong") != nil }
    }
}

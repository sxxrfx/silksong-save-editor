import Darwin

public struct Trouble: Error, Equatable {
    public let code: Int32
    public let path: String

    public init(_ path: String, code: Int32 = errno) {
        self.path = path
        self.code = code
    }

    public var words: String {
        switch code {
        case ENOSPC, EDQUOT: "the disk is full"
        case EACCES, EPERM, EROFS: "macOS doesn’t let the editor write there"
        case ENOENT: "the file or its folder is gone"
        case ENOTSUP: "this disk can’t swap two files, so saving here wouldn’t be safe"
        case EWOULDBLOCK: "another window is still saving"
        default: String(cString: strerror(code))
        }
    }
}

@discardableResult
func check(_ result: Int32, _ path: String) throws -> Int32 {
    if result < 0 { throw Trouble(path) }
    return result
}

public func readFile(_ path: String) throws -> [UInt8] {
    let file = try check(open(path, O_RDONLY), path)
    defer { close(file) }
    var info = stat()
    try check(fstat(file, &info), path)
    var bytes: [UInt8] = []
    var size = Int(info.st_size) + 1
    while true {
        let part = try [UInt8](unsafeUninitializedCapacity: size) { out, count in
            count = Darwin.read(file, out.baseAddress!, size)
            if count < 0 { count = 0; throw Trouble(path) }
        }
        if part.isEmpty { return bytes }
        if bytes.isEmpty { bytes = part } else { bytes += part }
        size = 65536
    }
}

/// Tests only note what is flushed, and don't wait for the disk.
public nonisolated(unsafe) var flush: (Int32) -> Int32 = { fcntl($0, F_BARRIERFSYNC) < 0 ? fsync($0) : 0 }

/// On return, macOS will put the file on the disk before anything that is written after it.
func writeFile(_ path: String, _ bytes: [UInt8], mode: mode_t = 0o644) throws {
    let file = try check(open(path, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, mode), path)
    defer { close(file) }
    do {
        var done = 0
        while done < bytes.count {
            let count = bytes.withUnsafeBytes { Darwin.write(file, $0.baseAddress! + done, bytes.count - done) }
            if count < 0, errno == EINTR { continue }
            if count <= 0 { throw Trouble(path) }
            done += count
        }
        fchmod(file, mode)
        try check(flush(file), path)
    } catch {
        unlink(path)
        throw error
    }
}

/// Two threads can do this in the same folder.
public func replaceFile(_ path: String, _ bytes: [UInt8]) throws {
    let folder = path[..<(path.lastIndex(of: "/") ?? path.startIndex)], part = "\(folder)/.part-\(getpid())-\(pthread_mach_thread_np(pthread_self()))"
    try makeFolder(String(folder))
    try writeFile(part, bytes)
    try check(rename(part, path), path)
}

public func makeFolder(_ path: String) throws {
    var part = ""
    for name in path.split(separator: "/") {
        part += "/" + name
        if mkdir(part, 0o755) < 0, errno != EEXIST, errno != EISDIR { throw Trouble(part) }
    }
}

public func names(in folder: String) -> [String] {
    guard let list = opendir(folder) else { return [] }
    defer { closedir(list) }
    var names: [String] = []
    while let entry = readdir(list) {
        let name = withUnsafePointer(to: &entry.pointee.d_name) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
        }
        if name != ".", name != ".." { names.append(name) }
    }
    return names
}

public func written(_ path: String) -> Double? {
    var info = stat()
    guard stat(path, &info) == 0 else { return nil }
    return Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9
}

public func now() -> Double {
    var time = timespec()
    clock_gettime(CLOCK_REALTIME, &time)
    return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
}

/// Tests hand in a clock that jumps, so that they prove the waiting without doing it.
public struct Time {
    public var now: () -> Double = Files.now
    public var pause: (Double) -> Void = { usleep(UInt32($0 * 1e6)) }
    public init() {}
}

public func real(_ path: String) -> String? {
    guard let found = realpath(path, nil) else { return nil }
    defer { free(found) }
    return String(cString: found)
}

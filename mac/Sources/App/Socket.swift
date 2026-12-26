import Darwin
import Dispatch
import Files

/// How the command line reaches the open window. Only this user can open the socket.
enum Socket {
    static let name = "socket"

    private static func connect(_ make: (Int32, UnsafePointer<sockaddr>, socklen_t) -> Int32, in folder: String) -> Int32? {
        // The path of a socket can't be longer than 104 bytes, so go to its folder first.
        guard chdir(folder) == 0 else { return nil }
        let file = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(name.utf8)) }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { make(file, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        if result == 0 { return file }
        close(file)
        return nil
    }

    static func ask(_ words: [String], in folder: String) -> (text: String, isGood: Bool)? {
        guard let file = connect(Darwin.connect, in: folder) else { return nil }
        defer { close(file) }
        send(Array(words.joined(separator: "\0").utf8), file)
        shutdown(file, SHUT_WR)
        guard let answer = receive(file), let first = answer.first else { return nil }
        return (String(decoding: answer.dropFirst(), as: UTF8.self), first == 1)
    }

    private static var listener: DispatchSourceRead?
    private static var waiting: Set<Int32> = []
    private static let talking = DispatchGroup()

    /// Answers on the main thread, but listens and talks on others, so that a slow caller holds nobody up.
    static func serve(in folder: String, _ answer: @escaping ([String], @escaping (String, Bool) -> Void) -> Void) -> Bool {
        if ask(["state"], in: folder) != nil { return false }
        try? makeFolder(folder)
        unlink(folder + "/" + name)
        let mask = umask(0o077)
        defer { umask(mask) }
        guard let file = connect(Darwin.bind, in: folder), listen(file, 128) == 0 else { return true }
        let source = DispatchSource.makeReadSource(fileDescriptor: file, queue: .global())
        source.setEventHandler {
            let one = accept(file, nil, nil)
            guard one >= 0 else { return }
            DispatchQueue.global().async {
                var yes: Int32 = 1
                setsockopt(one, SOL_SOCKET, SO_NOSIGPIPE, &yes, 4)
                guard let bytes = receive(one, within: 5) else { close(one); return }
                let words = String(decoding: bytes, as: UTF8.self).split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
                DispatchQueue.main.async {
                    waiting.insert(one)
                    answer(words) { finish(one, $0, $1) }
                }
            }
        }
        source.resume()
        listener = source
        return true
    }

    private static func finish(_ one: Int32, _ text: String, _ isGood: Bool) {
        guard waiting.remove(one) != nil else { return }
        DispatchQueue.global().async(group: talking) {
            var limit = timeval(tv_sec: 1, tv_usec: 0)
            setsockopt(one, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
            send([isGood ? 1 : 0] + Array(text.utf8), one)
            close(one)
        }
    }

    /// Whoever asked for something that closed the window still gets an answer.
    static func stop(in folder: String) {
        guard listener != nil else { return }
        unlink(folder + "/" + name)
        for one in waiting { finish(one, "", true) }
        _ = talking.wait(timeout: .now() + 1)
    }

    private static func send(_ bytes: [UInt8], _ file: Int32) {
        var done = 0
        while done < bytes.count {
            let count = bytes.withUnsafeBytes { write(file, $0.baseAddress! + done, bytes.count - done) }
            guard count > 0 else { return }
            done += count
        }
    }

    private static func receive(_ file: Int32, within seconds: Double? = nil) -> [UInt8]? {
        var all: [UInt8] = [], part = [UInt8](repeating: 0, count: 16384)
        let end = seconds.map { now() + $0 }
        while true {
            if let end {
                var wait = pollfd(fd: file, events: Int16(POLLIN), revents: 0)
                guard end > now(), poll(&wait, 1, Int32((end - now()) * 1000) + 1) > 0 else { return nil }
            }
            let count = read(file, &part, part.count)
            if count <= 0 { return all }
            all += part[..<count]
        }
    }
}

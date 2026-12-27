import Darwin
import Files

/// All tests are in one program. It loads the book and makes the saves once, and then copies of itself share the tests between them.
/// A test that crashes or hangs takes only its copy with it.
struct Test {
    let name: String, run: () throws -> Void
}

nonisolated(unsafe) var tests: [Test] = []
nonisolated(unsafe) private var wrong: [String] = []

func test(_ name: String, _ run: @escaping () throws -> Void) { tests.append(Test(name: name, run: run)) }

func test<T>(_ name: String, _ cases: [T], _ run: @escaping (T) throws -> Void) {
    for one in cases { test("\(name) [\(one)]") { try run(one) } }
}

func expect(_ good: @autoclosure () throws -> Bool, _ about: @autoclosure () -> String = "", file: StaticString = #fileID, line: Int = #line) {
    var why = about()
    do { if try good() { return } } catch { why += " threw \(error)" }
    guard wrong.count < 20 else { return }
    wrong.append("\(file):\(line)  \(source(file, line))\(why.isEmpty ? "" : "\n        \(why)")")
}

func need<T>(_ value: T?, file: StaticString = #fileID, line: Int = #line) throws -> T {
    guard let value else { throw Missing(what: "\(file):\(line)  \(source(file, line))") }
    return value
}

func expectThrows<E: Error>(_ kind: E.Type, _ about: String = "", file: StaticString = #fileID, line: Int = #line, _ run: () throws -> Void) {
    do { try run(); expect(false, "\(about) nothing was thrown", file: file, line: line) } catch { expect(error is E, "\(about) threw \(error)", file: file, line: line) }
}

/// The place for everything that the tests write. It is gone at the end.
nonisolated(unsafe) var box = ""
nonisolated(unsafe) private var folders = 0

struct Folder {
    let path: String
    init() {
        folders += 1
        path = "\(box)/\(getpid())-\(folders)"
        mkdir(path, 0o755)
    }
}

struct Missing: Error { let what: String }

private func source(_ file: StaticString, _ line: Int) -> String {
    let name = "\(file)".split(separator: "/").last ?? "", text = String(decoding: (try? readFile("Tests/\(name)")) ?? [], as: UTF8.self)
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    return line <= lines.count ? String(lines[line - 1].drop { $0 == " " }) : ""
}

/// Starts this program again with other words. Not `fork`: in such a copy Swift's own code can crash, and giving memory back changes `errno`.
func apart(_ words: [String], queue: Int32? = nil) -> pid_t {
    var id: pid_t = 0, files: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&files)
    defer { posix_spawn_file_actions_destroy(&files) }
    if let queue { posix_spawn_file_actions_adddup2(&files, queue, 0) }
    var list = ([CommandLine.arguments[0]] + words).map { strdup($0) } + [nil]
    defer { list.forEach { free($0) } }
    let trouble = posix_spawn(&id, CommandLine.arguments[0], &files, nil, &list, environ)
    precondition(trouble == 0, "can't start a copy: \(trouble)")
    return id
}

@discardableResult
func ended(_ child: pid_t) -> Int32 {
    var status: Int32 = 0
    while waitpid(child, &status, 0) < 0, errno == EINTR {}
    return status
}

func thread(_ work: @escaping () -> Void) -> () -> Void {
    final class Box { let work: () -> Void; init(_ work: @escaping () -> Void) { self.work = work } }
    var id: pthread_t?
    pthread_create(&id, nil, { box in
        Unmanaged<Box>.fromOpaque(box).takeRetainedValue().work()
        return nil
    }, Unmanaged.passRetained(Box(work)).toOpaque())
    return { pthread_join(id!, nil) }
}

/// What a copy does: it takes tests from the queue until there are none left.
/// The disk isn't waited for: a test says that everything is flushed in time, and the real app is tried on a real disk.
func work() {
    flush = { _ in 0 }
    let log = open(box + "/told", O_WRONLY | O_APPEND)
    func tell(_ line: String) { let bytes = Array((line + "\u{1}").utf8); _ = write(log, bytes, bytes.count) }
    var next: UInt16 = 0
    while read(0, &next, 2) == 2 {
        let test = tests[Int(next)], start = now()
        tell("began\u{2}\(next)")
        wrong = []
        alarm(60)
        do { try test.run() } catch { wrong.append((error as? Missing)?.what ?? "threw \(error)") }
        tell("ended\u{2}\(next)\u{2}\(now() - start)\u{2}\(wrong.joined(separator: "\n      "))")
    }
}

/// Runs the tests whose name has one of `words` in it, and says what failed.
func runTests(_ words: [String], copies: Int, times: Bool) -> Bool {
    let start = now(), chosen = tests.indices.filter { i in words.isEmpty || words.contains { tests[i].name.contains($0) } }
    guard !chosen.isEmpty else { print("No test is called that."); return false }
    var queue: [Int32] = [0, 0]
    pipe(&queue)
    _ = fcntl(queue[1], F_SETFD, FD_CLOEXEC)
    for i in chosen { withUnsafeBytes(of: UInt16(i)) { _ = write(queue[1], $0.baseAddress, 2) } }
    close(queue[1])
    let told = box + "/told"
    close(open(told, O_WRONLY | O_CREAT, 0o644))
    func copy() -> pid_t { apart(["work", box], queue: queue[0]) }
    var running = Set((0..<min(copies, chosen.count)).map { _ in copy() }), died = 0
    while !running.isEmpty {
        var status: Int32 = 0
        running.remove(waitpid(-1, &status, 0))
        if status != 0, died < 20 { died += 1; running.insert(copy()) }
    }
    var state: [Int: (seconds: Double?, wrong: String)] = [:]
    for line in String(decoding: (try? readFile(told)) ?? [], as: UTF8.self).split(separator: "\u{1}") {
        let parts = line.split(separator: "\u{2}", omittingEmptySubsequences: false), i = Int(parts[1])!
        state[i] = parts[0] == "began" ? (nil, "it crashed or took more than a minute") : (Double(parts[2]), String(parts[3]))
    }
    for i in chosen where state[i] == nil { state[i] = (nil, "it never ran") }
    let failed = chosen.filter { !state[$0]!.wrong.isEmpty }
    for i in failed { print("FAIL  \(tests[i].name)\n      \(state[i]!.wrong)") }
    if times { for i in chosen.sorted(by: { state[$0]!.seconds ?? 0 > state[$1]!.seconds ?? 0 }).prefix(25) { print("\(Int((state[i]!.seconds ?? 0) * 1000)) ms  \(tests[i].name)") } }
    print("\(chosen.count - failed.count) of \(chosen.count) tests passed in \(Int((now() - start) * 1000)) ms")
    return failed.isEmpty
}

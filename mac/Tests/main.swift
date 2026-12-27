import Core
import Darwin
import Files

setvbuf(stdout, nil, _IOLBF, 0)
nonisolated(unsafe) let book = readBook("Resources/things")!
let words = Array(CommandLine.arguments.dropFirst())
switch words.first {
case "make": try make(words[1])
case "work": box = words[1]; allTests(); work()
case "window": try window(words[1], words[2])
case "game": game(words[1])
case "dies": try dies(words[1], at: Int(words[2])!, words.dropFirst(3).map { World.GameStep(rawValue: $0)! })
case "full": exit(try full(disk: words[1], notes: words[2], part: Int(words[3])!, of: Int(words[4])!) ? 0 : 1)
case let word? where word.hasPrefix("--") && word != "--times": print("tests [WORD…] [--times], tests make FOLDER, tests full DISK NOTES PART PARTS"); exit(1)
default:
    var name = Array((getenv("TMPDIR").map { String(cString: $0) } ?? "/tmp/").appending("silksong-XXXXXX").utf8CString)
    box = real(String(cString: mkdtemp(&name)))!
    allTests()
    let good = runTests(words.filter { $0 != "--times" }, copies: 8, times: words.contains("--times"))
    removefile(box, nil, removefile_flags_t(REMOVEFILE_RECURSIVE))
    exit(good ? 0 : 1)
}

func allTests() {
    saveTests()
    ruleTests()
    changeTests()
    findTests()
    versionTests()
    slotTests()
    sessionTests()
    anyOrderTests()
    terminalTests()
    overviewTests()
    boardTests()
}

/// Made-up saves for trying the app.
func make(_ folder: String) throws {
    let folder = folder.hasPrefix("/") ? folder : String(cString: getcwd(nil, 0)) + "/" + folder
    func make(_ name: String, _ slot: Int, _ progress: Double, hoursAgo: Double) throws {
        let path = "\(folder)/\(name)", time = timeval(tv_sec: Darwin.time(nil) - Int(hoursAgo * 3600), tv_usec: 0)
        try replaceFile(path, Container.close(MadeUp.save(book, progress: progress, seed: UInt64(slot)), wrapped: true, aes))
        utimes(path, [time, time])
    }
    for (n, progress) in [0.04, 0.12, 0.2, 0.31, 0.38, 0.46, 0.55, 0.59].enumerated() {
        try make("user1.dat.bak\(n)", 1, progress, hoursAgo: 400 / Double(n + 1) - 40)
    }
    try make("user1.dat", 1, 0.62, hoursAgo: 2)
    try make("user2.dat", 2, 0.3, hoursAgo: 60)
    try make("user3.dat", 3, 0.02, hoursAgo: 500)
}

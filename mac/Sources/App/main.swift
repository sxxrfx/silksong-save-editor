import Core
import Foundation
import Editor
import Files

var words: [String] = [], options: [String: String] = [:]
do {
    var rest = Array(CommandLine.arguments.dropFirst())
    while !rest.isEmpty {
        let word = rest.removeFirst()
        switch word {
        case "--saves", "--data":
            guard !rest.isEmpty else { fail("\(word) needs a folder.") }
            options[word] = whole(rest.removeFirst())
        case "--json", "--anyway", "--hidden", "--again": options[word] = "yes"
        case "-h", "--help": words = ["help"]
        case _ where word.hasPrefix("--"): fail("There is no option called \(word). silksong help lists them.")
        // What macOS adds when it starts an app.
        case _ where word.hasPrefix("-psn_"): break
        case _ where word.hasPrefix("-NS") || word.hasPrefix("-Apple"): if !rest.isEmpty { rest.removeFirst() }
        case _ where word.hasPrefix("-") && words.isEmpty: fail("There is no option called \(word). silksong help lists them.")
        default: words.append(word)
        }
    }
}
let data = options["--data"] ?? Saves.home + "/Library/Application Support/Silksong Save Editor"
let program = real(CommandLine.arguments[0].contains("/") ? CommandLine.arguments[0] : ownPath()) ?? ownPath()

switch words.first {
case nil:
    if let lonely = ["--json", "--anyway"].first(where: { options[$0] != nil }) { fail("\(lonely) goes with a command. silksong help lists them.") }
    openWindow()
case "help": print(Commands.help)
case "state", "press", "click", "type", "key", "hover", "screenshot", "cua", "quit", "show-window":
    if words[0] == "screenshot", words.count > 1 { words[1] = whole(words[1]) }
    guard let answer = Socket.ask(words + (options["--json"] == nil ? [] : ["--json"]), in: data) else { fail("The window isn’t open. silksong opens it.") }
    finish(answer.text, answer.isGood)
default:
    guard let book = readBook(resources() + "/things") else { fail("The app is damaged: Resources/things is missing.") }
    if words[0] == "open" || words[0] == "export", words.count > 2 { words[2] = whole(words[2]) }
    let session = Session(book, data: data, folder: options["--saves"])
    do {
        let answer = try Commands(session, anyway: options["--anyway"] != nil).run(words)
        finish(options["--json"] == nil ? answer.text : answer.json.written, true)
    } catch { finish(error.words, false) }
}

func finish(_ text: String, _ isGood: Bool) -> Never {
    fputs(text + "\n", isGood ? stdout : stderr)
    exit(isGood ? 0 : 1)
}

func fail(_ text: String) -> Never { finish(text, false) }

/// From Terminal, macOS starts the app, so that it doesn't end with the Terminal window.
func openWindow() {
    if options["--hidden"] == nil, Socket.ask(["show-window"], in: data) != nil { exit(0) }
    if isatty(0) == 1, options["--again"] == nil, let end = program.range(of: ".app/") {
        var arguments = ["/usr/bin/open", "-n", String(program[..<end.lowerBound]) + ".app", "--args", "--again"]
        for (name, value) in options where name.hasPrefix("--saves") || name.hasPrefix("--data") { arguments += [name, value] }
        var pointers = arguments.map { strdup($0) } + [nil]
        execv(pointers[0], &pointers)
    }
    run(folder: options["--saves"], isHidden: options["--hidden"] != nil)
}

func whole(_ path: String) -> String {
    if path.hasPrefix("/") { return path }
    var here = [CChar](repeating: 0, count: Int(PATH_MAX))
    getcwd(&here, here.count)
    return String(cString: here) + "/" + path
}

func ownPath() -> String {
    var size: UInt32 = 0
    _NSGetExecutablePath(nil, &size)
    var path = [CChar](repeating: 0, count: Int(size))
    _NSGetExecutablePath(&path, &size)
    return String(cString: path)
}

func resources() -> String {
    guard let end = program.range(of: "/Contents/MacOS/", options: .backwards) else { return "Resources" }
    return program[..<end.lowerBound] + "/Contents/Resources"
}

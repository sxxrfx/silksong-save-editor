import Core
import Darwin
import Files

public struct Commands {
    public struct Wrong: Error { public let words: String }

    public struct Answer {
        public let text: String, json: Json
    }

    public static let help = """
    silksong                         open the window
    silksong list                    every slot
    silksong show 1 [tools rosaries] what a slot holds, all of it or only these
    silksong overview 1              how far it is, and what is missing
    silksong set 1 rosaries=50000 tools=all "Swift Step=off"
                                     change a slot and save it
    silksong versions 1              the versions of a slot, newest first
    silksong back 1 [2]              go back one version, or to number 2
    silksong name 1 0 "Before Act 3" give a version a name
    silksong copy 1 2                copy slot 1 to slot 2
    silksong open 1 file.dat         put a file into slot 1
    silksong export 1 file.json      write slot 1 to a new .json or .dat file
    silksong check 1                 prove that writing changes nothing else

    With the window open:
    silksong state [all]             what is on the screen
    silksong press "Save 2 changes"  press a control by its name
    silksong type "rosaries 50k"     type where the cursor is, or into Find
    silksong key cmd+z               press a key
    silksong hover "Swift Step"      point at something
    silksong click 300 200           click there, or drag to 2 more numbers
    silksong screenshot out.png      a picture of the window
    silksong cua start | stop        run cua-driver, for agents that click
    silksong quit                    close it

    --json           answer as JSON
    --saves FOLDER   use other saves than the game’s own
    --data FOLDER    keep versions and settings somewhere else
    --anyway         save although Silksong is open
    """

    let session: Session
    private var book: Book { session.book }

    public init(_ session: Session, anyway: Bool) {
        self.session = session
        session.remembers = false
        session.settings.asks = true
        session.savesAnyway = anyway
    }

    public func run(_ words: [String]) throws(Wrong) -> Answer {
        do { return try answer(words) } catch let wrong as Wrong { throw wrong } catch { throw Wrong(words: "That didn’t work, because \(reason(error)).") }
    }

    private func answer(_ words: [String]) throws -> Answer {
        guard ["list", "show", "overview", "set", "versions", "back", "name", "copy", "open", "export", "check"].contains(words[0]) else {
            throw Wrong(words: "There is no command called \"\(words[0])\". silksong help lists them.")
        }
        guard let saves = session.saves else { throw Wrong(words: "There are no Silksong saves on this Mac.") }
        if words[0] == "list" { return list() }
        guard words.count > 1, let number = Int(words[1]), (1...4).contains(number) else {
            throw Wrong(words: "Say which slot, 1 to 4: silksong \(words[0]) 1")
        }
        let rest = Array(words.dropFirst(2))
        if !["versions", "back", "name"].contains(words[0]) { session.settings.bringIn = false }
        session.open(number)
        switch words[0] {
        case "copy", "open", "versions", "back": break
        default:
            if session.place == .empty { throw Wrong(words: "Slot \(number) is empty.") }
            if session.place == .damaged { throw Wrong(words: "Slot \(number) can’t be read, because \(session.why).") }
        }
        switch words[0] {
        case "show": return try show(rest)
        case "overview": return overview(session.overview!)
        case "set": return try set(rest)
        case "versions": return versions()
        case "back": return try back(rest.first)
        case "name":
            guard rest.count == 2, let version = Int(rest[0]), let index = index(version) else { throw Wrong(words: "Like this: silksong name 1 0 \"Before Act III\"") }
            session.rename(session.versions[index], rest[1])
            return try done()
        case "copy":
            guard let other = rest.first.flatMap({ Int($0) }), (1...4).contains(other), other != number else { throw Wrong(words: "Say where to: silksong copy \(number) 2") }
            guard session.place != .empty else { throw Wrong(words: "Slot \(number) is empty.") }
            session.copy(to: other)
            return try done()
        case "open":
            guard let path = rest.first else { throw Wrong(words: "Say which file: silksong open \(number) file.dat") }
            session.open(file: path)
            return try done()
        case "export": return try export(rest.first)
        default: return try check(saves.slot(number))
        }
    }

    private func done(_ more: [Json.Field] = [], before: String = "") throws -> Answer {
        if session.isAsking { throw Wrong(words: "Silksong is open. It writes over the save when you next rest at a bench. Quit it first, or add --anyway if it’s at the main menu.") }
        if let note = session.note, note.isTrouble { throw Wrong(words: note.text) }
        let text = session.note?.text ?? "Done."
        return Answer(text: before + text, json: .object([Json.Field("done", .text(text))] + more))
    }

    private func list() -> Answer {
        let slots = session.slots()
        let lines = slots.map { slot in
            slot.sheet.map { "\(slot.number)  \(pad("\($0.completion)%", 5)) \(Moment(slot.time).words)" }
                ?? "\(slot.number)  \(slot.isEmpty ? "empty" : "can’t be read")"
        }
        return Answer(text: lines.joined(separator: "\n"), json: .list(slots.map { slot in
            .object([Json.Field("slot", .int(slot.number)), Json.Field("complete", slot.sheet.map { .int($0.completion) } ?? .atom("null")),
                     Json.Field("saved", .int(Int(slot.time))), Json.Field("empty", .bool(slot.isEmpty))])
        }))
    }

    enum Found { case things([Int]), field(String), worn }

    func find(_ name: String) throws -> Found {
        let word = name.lowercased().filter { $0.isLetter || $0.isNumber }
        func same(_ text: String) -> Bool { text.lowercased().filter { $0.isLetter || $0.isNumber } == word }
        if let i = book[name] { return .things([i]) }
        if let section = book.sections.first(where: { same($0.name) }) { return .things(Array(section.things)) }
        let named = book.things.indices.filter { same(book.things[$0].name) }
        if !named.isEmpty { return .things([named[0]]) }
        if let i = book.things.firstIndex(where: { same($0.id) }) { return .things([i]) }
        if let group = book.sections.flatMap(\.groups).first(where: { same($0.name) }) { return .things(Array(group.things)) }
        if word == "crestworn" || word == "worn" { return .worn }
        if let player = session.draft?.now, let field = book.fields(in: player).first(where: { $0 == name }) { return .field(field) }
        let names = book.things.map(\.name) + book.sections.map(\.name) + book.sections.flatMap { $0.groups.map(\.name) }
        let near = book.nearest(name, names).map { " Did you mean \"\($0)\"?" } ?? ""
        throw Wrong(words: "Nothing in the save is called \"\(name)\".\(near)\nNothing was changed.")
    }

    private func show(_ names: [String]) throws -> Answer {
        let sheet = session.draft!.sheet
        let keys: [Key] = names.isEmpty ? book.things.indices.map { .thing($0) } : try names.flatMap { name -> [Key] in
            switch try find(name) {
            case .things(let things): things.map { .thing($0) }
            case .field(let field): [.field(field)]
            case .worn: [.worn]
            }
        }
        let rows = keys.map { (book.name($0), book.words($0, session.draft!.value($0))) }
        let wide = rows.map(\.0.count).max() ?? 0
        let head = names.isEmpty ? "Slot \(session.number), \(sheet.completion)% complete, \(session.versions.last.map { Moment($0.time).inside } ?? "")\n" : ""
        return Answer(text: head + rows.map { pad($0.0, wide + 2) + $0.1 }.joined(separator: "\n"),
                      json: .object([Json.Field("slot", .int(session.number)), Json.Field("complete", .int(sheet.completion)),
                                     Json.Field("values", .list(keys.map(row)))]))
    }

    private func overview(_ facts: Overview) -> Answer {
        let time = facts.time
        let lines = ["Slot \(session.number), \(facts.complete)% complete", "\(time.big) \(time.words)", facts.whatIsMissing] + facts.parts.map(\.words)
        return Answer(text: lines.joined(separator: "\n"), json: .object([
            Json.Field("slot", .int(session.number)), Json.Field("complete", .int(facts.complete)), Json.Field("minutes", .int(facts.minutes)),
            Json.Field("act", .text(facts.act)), Json.Field("missing", .int(facts.missing)),
            Json.Field("sections", .list(facts.parts.map { .object([Json.Field("name", .text($0.name)), Json.Field("all", .int($0.all)), Json.Field("missing", .int($0.missing))]) })),
        ]))
    }

    private func row(_ key: Key) -> Json {
        let value = session.draft!.value(key)
        var fields = [Json.Field("name", .text(book.name(key)))]
        if case .thing(let i) = key { fields.append(Json.Field("key", .text(book.things[i].key))) }
        if case .number(let number) = value { fields.append(Json.Field("value", .int(number))) }
        fields.append(Json.Field("words", .text(book.words(key, value))))
        return .object(fields)
    }

    private func set(_ changes: [String]) throws -> Answer {
        guard !changes.isEmpty else { throw Wrong(words: "Say what to change: silksong set \(session.number) rosaries=50000") }
        var edits: [(key: Key, value: Value)] = []
        for change in changes {
            guard let equals = change.lastIndex(of: "=") else { throw Wrong(words: "\"\(change)\" needs a value, like \(change)=1. Nothing was changed.") }
            let name = String(change[..<equals]), value = String(change[change.index(after: equals)...])
            switch try find(name) {
            case .things(let things):
                for i in things where things.count == 1 || book.things[i].goal != nil { edits.append((.thing(i), .number(try number(value, for: i, only: things.count == 1)))) }
            case .field(let field):
                guard let fits = book.fitting(value, for: field, in: session.draft!.now) else { throw Wrong(words: "\"\(value)\" doesn’t fit \(field). Nothing was changed.") }
                edits.append((.field(field), .text(fits)))
            case .worn:
                guard case .things(let crest) = try find(value), let i = crest.first, !book.slots(of: i).isEmpty else { throw Wrong(words: "\"\(value)\" isn’t a crest. Nothing was changed.") }
                edits.append((.worn, .text(book.things[i].id)))
            }
        }
        session.apply(edits, "from the command line")
        let keys = session.changes, draft = session.draft!
        guard !keys.isEmpty else { return Answer(text: "Nothing to change.", json: .object([Json.Field("changes", .list([]))])) }
        let wide = keys.map { book.name($0).count }.max() ?? 0
        let lines = keys.map { "\(pad(book.name($0), wide + 2))\(book.words($0, draft.oldValue($0))) to \(book.words($0, draft.value($0)))\n" }.joined()
        let json = keys.map(row)
        session.save()
        return try done([Json.Field("changes", .list(json))], before: lines)
    }

    private func number(_ text: String, for i: Int, only: Bool) throws -> Int {
        let thing = book.things[i], word = text.lowercased()
        if ["all", "on", "yes", "max"].contains(word) { return max(thing.goal ?? thing.range.upperBound, session.draft!.sheet[i]) }
        if ["none", "off", "no"].contains(word) { return thing.range.lowerBound }
        if let choice = thing.choices?.firstIndex(where: { $0.lowercased() == word }) { return choice }
        if let (_, number) = book.command("rosaries " + word) {
            guard thing.range.contains(number) else { throw Wrong(words: "\(thing.name) goes from \(thing.range.lowerBound) to \(grouped(thing.range.upperBound)). Nothing was changed.") }
            return number
        }
        let choices = thing.choices.map { ": " + $0.joined(separator: ", ") } ?? " a whole number"
        throw Wrong(words: "\"\(text)\" doesn’t fit \(thing.name). It takes\(choices). Nothing was changed.")
    }

    private func index(_ number: Int) -> Int? {
        let index = session.versions.count - 1 - number
        return session.versions.indices.contains(index) ? index : nil
    }

    private func versions() -> Answer {
        let all = Array(session.versions.reversed()), current = session.current.map { session.versions.count - 1 - $0 }
        return Answer(text: all.enumerated().map { i, version in
            let title = session.title(version)
            return "\(pad("\(i)", 4))\(pad(Moment(version.time).words, 20))\(title.isEmpty || title == version.about ? version.about : "\(title) (\(version.about))")\(i == current ? "  < in the slot now" : "")"
        }.joined(separator: "\n"), json: .list(all.enumerated().map { i, version in
            .object([Json.Field("number", .int(i)), Json.Field("time", .int(Int(version.time))), Json.Field("about", .text(version.about)),
                     Json.Field("title", .text(session.title(version))), Json.Field("current", .bool(i == current))])
        }))
    }

    private func back(_ number: String?) throws -> Answer {
        let index: Int?
        if let number { index = Int(number).flatMap(self.index) } else { index = session.current.map { $0 - 1 } }
        guard let index, index >= 0 else { throw Wrong(words: "There is no such version. silksong versions \(session.number) lists them.") }
        session.goBack(index)
        return try done()
    }

    private func export(_ path: String?) throws -> Answer {
        guard let path, path.hasSuffix(".json") || path.hasSuffix(".dat") else { throw Wrong(words: "Say where to: silksong export \(session.number) file.json, or file.dat") }
        guard access(path, F_OK) != 0 else { throw Wrong(words: "\(path) is there already.") }
        let text = session.draft!.base.text
        do { try replaceFile(path.hasPrefix("/") ? path : "./" + path, path.hasSuffix(".json") ? text : Container.close(text, wrapped: true, aes)) } catch {
            throw Wrong(words: "\(path) can’t be written, because \(reason(error)).")
        }
        return Answer(text: "Slot \(session.number) is in \(path).", json: .object([Json.Field("file", .text(path))]))
    }

    private func check(_ slot: Slot) throws -> Answer {
        let file = try slot.read() ?? [], save = try Save(file: file, aes)
        guard try Save(file: Container.close(save.text(with: save.player), wrapped: save.wrapped, aes), aes).says(save) else {
            throw Wrong(words: "Slot \(session.number) isn’t the same after writing it back. Don’t change it with this version of the editor.")
        }
        return Answer(text: "Read slot \(session.number) and wrote it to a copy. The two are the same.", json: .object([Json.Field("same", .bool(true))]))
    }

    private func pad(_ text: String, _ wide: Int) -> String { text + String(repeating: " ", count: max(0, wide - text.count)) }
}

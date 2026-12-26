import Core
import Files

/// How far a save is. The window draws it, and the command line writes it.
public struct Overview: Equatable {
    public struct Part: Equatable {
        public let name: String, all: Int, missing: Int
        public var here: Int { all - missing }
        public var words: String { missing == 0 ? "\(name), all \(all) here" : "\(name), \(missing) of \(all) missing" }
    }

    public let complete: Int, minutes: Int, act: String, parts: [Part]
    public var all: Int { parts.reduce(0) { $0 + $1.all } }
    public var missing: Int { parts.reduce(0) { $0 + $1.missing } }
    public var most: Int? { parts.indices.filter { parts[$0].missing > 0 }.max { parts[$0].missing < parts[$1].missing } }
    public var nearest: Int? { parts.indices.filter { parts[$0].missing > 0 }.min { parts[$0].missing < parts[$1].missing } }

    public init(_ sheet: Sheet, _ book: Book) {
        complete = sheet.completion
        minutes = book.things.firstIndex { $0.kind == .time }.map { sheet[$0] } ?? 0
        act = book.things.firstIndex { $0.kind == .act }.map { book.things[$0].words(sheet[$0]) } ?? ""
        parts = book.sections.map { section in
            Part(name: section.name, all: section.things.count, missing: section.things.filter { !book.has($0, sheet) }.count)
        }
    }

    /// The hours alone are the big number. The minutes go with the words.
    public var time: (big: String, words: String) {
        let hours = minutes / 60, left = minutes % 60
        return hours == 0 ? ("\(left) min", "of play, in \(act)") : ("\(grouped(hours)) h", (left == 0 ? "" : "\(left) min ") + "of play, in \(act)")
    }

    public var whatIsMissing: String { missing == 0 ? "Nothing is missing" : "\(count(missing, "thing")) \(missing == 1 ? "is" : "are") missing" }
}

extension Session {
    public var overview: Overview? { sheet.map { Overview($0, book) } }
}

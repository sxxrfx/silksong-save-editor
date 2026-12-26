import Core
import Darwin
import Files

public func count(_ number: Int, _ word: String) -> String { "\(grouped(number)) \(word)\(number == 1 ? "" : "s")" }

public struct Moment {
    private let then: tm, days: Int

    public init(_ time: Double, now: Double = now()) {
        func parts(_ time: Double) -> tm {
            var seconds = time_t(time), out = tm()
            localtime_r(&seconds, &out)
            return out
        }
        func noon(_ day: tm) -> time_t {
            var day = day
            (day.tm_hour, day.tm_min, day.tm_sec, day.tm_isdst) = (12, 0, 0, -1)
            return mktime(&day)
        }
        then = parts(time)
        days = Int((Double(noon(parts(now)) - noon(then)) / 86400).rounded())
    }

    public var clock: String { pad(then.tm_hour) + ":" + pad(then.tm_min) }

    public var day: String {
        if days == 0 { return "Today" }
        if days == 1 { return "Yesterday" }
        let week = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][Int(then.tm_wday)]
        let month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][Int(then.tm_mon)]
        return days > 0 && days < 300 ? "\(week) \(then.tm_mday) \(month)" : "\(then.tm_mday) \(month) \(1900 + then.tm_year)"
    }

    public var words: String { day + ", " + clock }
    public var inside: String { days == 0 || days == 1 ? words.lowercased() : words }

    private func pad(_ number: Int32) -> String { (number < 10 ? "0" : "") + String(number) }
}

extension Version {
    public func title(_ note: @autoclosure () -> String) -> String {
        if !name.isEmpty { return name }
        switch kind {
        case .game: return ""
        case .gameCopy: return "Kept by the game"
        case .wentBack: return "You went back"
        case .notUsed: return "Didn’t go in"
        case .edited, .file:
            let note = note()
            return note.isEmpty ? (kind == .file ? "From a file" : "You") : note
        }
    }

    public var about: String {
        switch kind {
        case .game: "Saved by the game"
        case .gameCopy: "Copy the game kept"
        case .edited: "Changed by you"
        case .wentBack: "You went back"
        case .file: "From a file"
        case .notUsed: "Changed by you, but the game saved first"
        }
    }
}

extension Book {
    public func name(_ key: Key) -> String {
        switch key {
        case .thing(let i): things[i].name
        case .slot(let crest, let i): "\(things[crest].name), slot \(i + 1)"
        case .open(let crest, let i): "\(things[crest].name), slot \(i + 1) open"
        case .worn: "Crest worn"
        case .field(let name): name
        }
    }

    public func words(_ key: Key, _ value: Value) -> String {
        switch key {
        case .thing(let i): things[i].words(value.number)
        case .slot: value.text.isEmpty ? "Empty" : tool(value.text).map { things[$0].name } ?? value.text
        case .open: value.number > 0 ? "Open" : "Closed"
        case .worn: self["crest:" + value.text].map { things[$0].name } ?? value.text
        case .field: value.text
        }
    }

    public func tool(_ id: String) -> Int? { self["tool:" + id] }

    public func summary(_ keys: [Key]) -> String {
        guard let first = keys.first else { return "" }
        return keys.count == 1 ? name(first) : "\(name(first)) and \(keys.count - 1) more"
    }
}

public let tray = ["Attack", "Defend", "Explore", "Silk Skill"]

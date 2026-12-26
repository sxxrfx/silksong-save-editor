/// Everything the editor knows by name, from `data/things.tsv`.
public struct Book: Sendable {
    public struct Section: Sendable {
        public let id: String, name: String
        public var groups: [Group] = []
        public var things: Range<Int> { groups[0].things.lowerBound..<groups[groups.count - 1].things.upperBound }
    }

    public struct Group: Sendable {
        public let name: String
        public var things: Range<Int>
    }

    public private(set) var sections: [Section] = []
    public private(set) var things: [Thing] = []
    private var places: [String: Int] = [:]
    private var ownFields: [String: Int] = [:]

    public init(_ text: String) {
        for line in text.split(separator: "\n") {
            let cells = line.split(separator: "\t", omittingEmptySubsequences: false)
            switch line.utf8.first {
            case UInt8(ascii: "="):
                sections.append(Section(id: String(cells[0].dropFirst()), name: String(cells[1])))
            case UInt8(ascii: "+"):
                sections[sections.count - 1].groups.append(Group(name: String(line.dropFirst()), things: things.count..<things.count))
            default:
                let thing = Thing(cells, group: sections[sections.count - 1].groups.last!.name)
                places[thing.key] = things.count
                if thing.isField { ownFields[thing.id] = things.count }
                things.append(thing)
                let section = sections.count - 1, group = sections[section].groups.count - 1
                sections[section].groups[group].things = sections[section].groups[group].things.lowerBound..<things.count
            }
        }
    }

    public subscript(key: String) -> Int? { places[key] }
    public func thing(field: String) -> Int? { ownFields[field] }
    public func section(of thing: Int) -> Int { sections.firstIndex { $0.things.contains(thing) }! }
}

public struct Thing: Sendable {
    public enum Kind: Equatable, Sendable {
        case level(ClosedRange<Int>, also: [String], free: Bool)
        case count(max: Int), shards, act, steel, time
        case flag(also: String?)
        case tool(type: Int, storage: Int, counted: String?, flags: [String])
        case carry(storage: Int), refill(max: Int)
        case crest(before: String?, slots: [Int], locked: [Bool])
        case vest(field: String, type: Int)
        case item(max: Int?, flag: String?), memento(flag: String?)
        case relic, materium, quest, foe(kills: Int)
    }

    public let key: String, id: String, name: String, about: String, group: String
    public let pictures: [Int]
    public let kind: Kind

    init(_ cells: [Substring], group: String) {
        func cell(_ i: Int) -> String? { i < cells.count && !cells[i].isEmpty ? String(cells[i]) : nil }
        func number(_ i: Int) -> Int { cell(i).flatMap { Int($0) } ?? 0 }
        func digits(_ i: Int) -> [Int] { (cell(i) ?? "").compactMap(\.wholeNumberValue) }
        id = String(cells[1])
        key = "\(cells[0]):\(id)"
        name = String(cells[2])
        about = cell(4) ?? ""
        self.group = group
        pictures = cells[3].split(separator: "|").compactMap { Int($0) }
        kind = switch cells[0] {
        case "level": .level(number(5)...number(6), also: (cell(7) ?? "").split(separator: ",").map(String.init), free: cell(8) != nil)
        case "count": .count(max: number(5))
        case "shards": .shards
        case "act": .act
        case "steel": .steel
        case "time": .time
        case "flag": .flag(also: cell(6))
        case "tool": .tool(type: number(5), storage: number(6), counted: number(7) == 1 ? cell(8) : nil,
                           flags: (cell(9) ?? "").split(separator: ",").map(String.init))
        case "carry": .carry(storage: number(5))
        case "refill": .refill(max: number(5))
        case "crest": .crest(before: cell(5), slots: digits(6), locked: digits(7).map { $0 == 1 })
        case "vest": .vest(field: cell(5)!, type: number(6))
        case "item": .item(max: number(5) == 0 ? nil : number(5), flag: cell(6))
        case "memento": .memento(flag: cell(6))
        case "got": cell(5) == "Relics" ? .relic : .materium
        case "quest": .quest
        case "foe": .foe(kills: max(1, number(5)))
        default: fatalError("Unknown kind \(cells[0])")
        }
    }

    var isField: Bool {
        switch kind {
        case .level, .count, .shards, .steel, .flag: true
        default: false
        }
    }

    public var range: ClosedRange<Int> {
        switch kind {
        case .level(let range, _, _): range
        case .flag, .tool, .crest, .vest, .materium: 0...1
        case .act, .steel, .memento, .relic, .quest: 0...2
        case .time: 0...59_999
        default: 0...Int(Int32.max)
        }
    }

    public var goal: Int? {
        switch kind {
        case .level(let range, _, let free): free ? nil : range.upperBound
        case .count, .shards, .act, .steel, .time, .carry, .refill: nil
        case .quest: 2
        case .foe(let kills): kills
        default: 1
        }
    }

    public func isDone(_ value: Int) -> Bool { goal.map { value >= $0 } ?? true }

    public var choices: [String]? {
        switch kind {
        case .act: ["Act I", "Act II", "Act III"]
        case .steel: ["Off", "On", "Ended"]
        case .quest: ["Not found", "Accepted", "Done"]
        case .memento: ["Not found", "With Hornet", "On show"]
        case .relic: ["Not found", "With Hornet", "Handed in"]
        case .materium: ["Not found", "Found"]
        case .crest: ["Locked", "Unlocked"]
        case .flag:
            switch group {
            case "Bosses": ["Not beaten", "Beaten"]
            case "Threefold Melody", "Abilities": ["Not learned", "Learned"]
            case "Bellways", "Ventrica", "Bellshrines": ["Closed", "Open"]
            case "Lost fleas": ["Not found", "Found"]
            default: ["Not owned", "Owned"]
            }
        case .tool, .vest: ["Not owned", "Owned"]
        default: nil
        }
    }

    public var isSwitch: Bool { choices?.count == 2 }

    public func words(_ value: Int) -> String {
        if let choices, choices.indices.contains(value) { return choices[value] }
        switch kind {
        case .level(let range, _, _): return "\(value) of \(range.upperBound)"
        case .time: return "\(value / 60) h \(value % 60) min"
        case .foe(let kills): return "\(grouped(value)) of \(kills) killed"
        default: return grouped(value)
        }
    }

    public func picture(for value: Int) -> Int? {
        guard case .level(let range, _, _) = kind else { return pictures.first }
        return pictures.isEmpty ? nil : pictures[max(0, min(pictures.count - 1, value - range.lowerBound))]
    }
}

public func grouped(_ number: Int) -> String {
    var out = "", digits = String(number.magnitude)
    while digits.count > 3 {
        out = "," + digits.suffix(3) + out
        digits.removeLast(3)
    }
    return (number < 0 ? "-" : "") + digits + out
}

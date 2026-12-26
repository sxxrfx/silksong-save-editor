import Core

public struct Tile: Equatable {
    public enum Ring: Equatable { case none, change, past, thin }

    public var isLit = true
    public var badge = ""
    public var ring = Ring.none
    public var isWorn = false

    public init(badge: String = "") { self.badge = badge }
}

extension Book {
    public func has(_ i: Int, _ sheet: Sheet) -> Bool { things[i].isDone(sheet[i]) }

    func badge(_ i: Int, _ value: Int) -> String {
        switch things[i].kind {
        case .level(let range, _, let free): return value > range.lowerBound || range.lowerBound > 0 || free ? "\(value)" : ""
        case .quest, .memento, .relic: return value == 1 ? "…" : ""
        case .act: return ["I", "II", "III"][min(value, 2)]
        case .time: return value < 60 ? "\(value)m" : "\(value / 60)h"
        case .count, .shards, .carry, .refill, .item, .foe:
            return value == 0 ? "" : value < 10_000 ? "\(value)" : value < 10_000_000 ? "\(value / 1000)k" : "\(value / 1_000_000)M"
        case .flag, .steel, .tool, .crest, .vest, .materium: return ""
        }
    }
}

extension Session {
    public func tile(_ i: Int, _ sheet: Sheet) -> Tile {
        let value = sheet[i], thing = book.things[i]
        var tile = Tile(badge: book.badge(i, value))
        tile.isLit = thing.kind == .steel ? value > 0 : book.has(i, sheet) || !tile.badge.isEmpty
        if case .crest = thing.kind { tile.isWorn = sheet.worn == thing.id }
        guard let draft else { return tile }
        func differ(_ a: Sheet, _ b: Sheet) -> Bool {
            a[i] != b[i] || book.slots(of: i).indices.contains { a[.slot(crest: i, $0)] != b[.slot(crest: i, $0)] || a[.open(crest: i, $0)] != b[.open(crest: i, $0)] }
        }
        if seen != nil {
            if differ(sheet, draft.sheet) {
                tile.ring = thing.choices == nil && book.has(i, sheet) == book.has(i, draft.sheet) ? .thin : .past
            } else if differ(draft.sheet, draft.was) { tile.ring = .change }
        } else if differ(sheet, draft.was) { tile.ring = .change }
        return tile
    }
}

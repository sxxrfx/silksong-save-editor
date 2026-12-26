public struct Sheet: Equatable, Sendable {
    public var numbers: [Int32]
    public var slots: [Key: Value]
    public var worn: String
    public var completion: Int

    public init(_ player: Player, _ book: Book) {
        numbers = book.things.indices.map { Int32(clamping: book.number($0, in: player)) }
        slots = [:]
        for (i, thing) in book.things.enumerated() {
            let places = book.slots(of: i).indices
            for slot in places {
                slots[.slot(crest: i, slot)] = book.value(.slot(crest: i, slot), in: player)
                if case .crest(_, _, let locked) = thing.kind, locked[slot] {
                    slots[.open(crest: i, slot)] = book.value(.open(crest: i, slot), in: player)
                }
            }
        }
        worn = player["CurrentCrestID"]?.string ?? ""
        completion = book.completion(of: player)
    }

    public subscript(thing: Int) -> Int { Int(numbers[thing]) }

    public subscript(key: Key) -> Value {
        switch key {
        case .thing(let i): .number(self[i])
        case .worn: .text(worn)
        default: slots[key] ?? .number(1)
        }
    }

    public func differences(from old: Sheet) -> [Key] {
        var keys: [Key] = numbers.indices.filter { numbers[$0] != old.numbers[$0] }.map { .thing($0) }
        if worn != old.worn { keys.append(.worn) }
        keys += slots.filter { old.slots[$0.key] != $0.value }.keys.sorted { "\($0)" < "\($1)" }
        return keys
    }
}

/// The changes are kept as a list, so that they can move onto a newer save.
public struct Draft: Sendable {
    public struct Step: Sendable {
        public let label: String
        public let edits: [(key: Key, value: Value)]
    }

    public let book: Book
    public private(set) var base: Save
    public private(set) var was: Sheet
    public private(set) var now: Player
    public private(set) var sheet: Sheet
    public private(set) var steps: [Step] = []
    public private(set) var undone: [Step] = []

    public init(_ save: Save, _ book: Book) {
        self.book = book
        base = save
        now = save.player
        was = Sheet(save.player, book)
        sheet = was
    }

    public var changes: [Key] {
        var keys = sheet.differences(from: was), seen: Set<String> = []
        for step in steps {
            for case (.field(let name), _) in step.edits where seen.insert(name).inserted {
                if now[name] != base.player[name] { keys.append(.field(name)) }
            }
        }
        return keys
    }

    public func value(_ key: Key) -> Value {
        if case .field = key { book.value(key, in: now) } else { sheet[key] }
    }

    public func oldValue(_ key: Key) -> Value {
        if case .field = key { book.value(key, in: base.player) } else { was[key] }
    }

    @discardableResult
    public mutating func apply(_ edits: [(key: Key, value: Value)], _ label: String) -> Bool {
        var next = now
        let edits = edits.filter { edit in
            if book.value(edit.key, in: next) == edit.value { return false }
            book.set(edit.key, to: edit.value, in: &next)
            return true
        }
        let sheet = Sheet(next, book)
        guard sheet != self.sheet || edits.contains(where: { if case .field = $0.key { true } else { false } }) else { return false }
        now = next
        self.sheet = sheet
        steps.append(Step(label: label, edits: edits))
        undone = []
        return true
    }

    @discardableResult
    public mutating func undo() -> String? {
        guard let step = steps.popLast() else { return nil }
        undone.append(step)
        replay()
        return step.label
    }

    @discardableResult
    public mutating func redo() -> String? {
        guard let step = undone.popLast() else { return nil }
        steps.append(step)
        replay()
        return step.label
    }

    public mutating func forget(_ keys: [Key]) {
        guard let at = steps.lastIndex(where: { $0.edits.allSatisfy { keys.contains($0.key) } }) else { return }
        steps.remove(at: at)
        replay()
    }

    public mutating func dropAll() {
        undone += steps.reversed()
        steps = []
        replay()
    }

    public mutating func move(onto save: Save) {
        base = save
        was = Sheet(save.player, book)
        replay()
        if changes.isEmpty { steps = [] }
    }

    private mutating func replay() {
        now = base.player
        for step in steps { for edit in step.edits { book.set(edit.key, to: edit.value, in: &now) } }
        sheet = Sheet(now, book)
    }

    /// Without changes it is the text that was read, byte for byte.
    public var text: [UInt8] {
        guard !changes.isEmpty else { return base.text }
        var player = now
        if player["completionPercentage"] != nil { player.set("completionPercentage", sheet.completion) }
        return base.text(with: player)
    }

    public func missing(in things: some Sequence<Int>) -> [(key: Key, value: Value)] {
        things.compactMap { i in
            guard let goal = book.things[i].goal, !book.things[i].isDone(sheet[i]) else { return nil }
            return (.thing(i), .number(goal))
        }
    }
}

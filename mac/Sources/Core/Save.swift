public struct Save: Sendable {
    public let text: [UInt8]
    public let wrapped: Bool
    public var player: Player
    private let place: Range<Int>

    public init(file: [UInt8], _ cipher: Container.Cipher) throws(Unreadable) {
        let (text, wrapped) = try Container.open(file, cipher)
        try self.init(text: text, wrapped: wrapped)
    }

    public init(text: [UInt8], wrapped: Bool) throws(Unreadable) {
        guard String(validating: text, as: UTF8.self) != nil else { throw .damaged }
        let found = try? text.withUnsafeBufferPointer { bytes -> (Json?, Range<Int>) in
            var reader = JsonReader(bytes), player: Json?, place = 0..<0
            try reader.each("{", "}") { reader in
                let name = try reader.name()
                guard reader.text(name) == "playerData", player == nil else { return try reader.skip() }
                let start = reader.at
                player = try reader.value()
                place = start..<reader.at
            }
            reader.space()
            guard reader.at == bytes.count else { throw JsonReader.Wrong() }
            return (player, place)
        }
        guard let found else { throw .damaged }
        guard case .object(let fields)? = found.0 else { throw .notASave }
        player = Player(fields)
        guard player["silkMax"] != nil else { throw player["geo"] == nil ? .notASave : .firstGame }
        self.text = text
        self.wrapped = wrapped
        place = found.1
    }

    /// Line breaks between the player's values don't count: the game reads the same.
    public func says(_ other: Save) -> Bool {
        player.fields == other.player.fields && text[..<place.lowerBound] == other.text[..<other.place.lowerBound] && text[place.upperBound...] == other.text[other.place.upperBound...]
    }

    /// Everything outside `playerData` stays byte for byte.
    public func text(with player: Player) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(text.count + 4096)
        out += text[..<place.lowerBound]
        Json.object(player.fields).write(to: &out)
        out += text[place.upperBound...]
        return out
    }
}

public struct Player: Sendable {
    public private(set) var fields: [Json.Field]
    private var places: [String: Int]
    private var rows: [Table: [String: Int]] = [:]

    public enum Table: String, CaseIterable, Sendable {
        case tools = "Tools", liquids = "ToolLiquids", extras = "ExtraToolEquips", crests = "ToolEquips"
        case items = "Collectables", relics = "Relics", mementos = "MementosDeposited"
        case materium = "MateriumCollected", quests = "QuestCompletionData", journal = "EnemyJournalKillData"

        var list: String { self == .journal ? "list" : "savedData" }
        var inside: String { self == .journal ? "Record" : "Data" }

        /// What the game writes for a row that nothing has happened to yet.
        var blank: Json {
            let off = Json.bool(false), none = Json.int(0)
            return switch self {
            case .tools: .object([Json.Field("IsUnlocked", off), Json.Field("IsHidden", off), Json.Field("HasBeenSeen", off),
                                  Json.Field("HasBeenSelected", off), Json.Field("AmountLeft", none)])
            case .liquids: .object([Json.Field("RefillsLeft", none), Json.Field("SeenEmptyState", off), Json.Field("UsedExtra", off)])
            case .extras: .object([Json.Field("EquippedTool", .text("")), Json.Field("IsUnlocked", off)])
            case .crests: .object([Json.Field("IsUnlocked", off), Json.Field("Slots", .list([])), Json.Field("DisplayNewIndicator", off)])
            case .items: .object([Json.Field("Amount", none), Json.Field("IsSeenMask", none), Json.Field("AmountWhileHidden", none)])
            case .relics: .object([Json.Field("IsCollected", off), Json.Field("IsDeposited", off), Json.Field("HasSeenInRelicBoard", off)])
            case .mementos: .object([Json.Field("IsDeposited", off), Json.Field("HasSeenInRelicBoard", off)])
            case .materium: .object([Json.Field("IsCollected", off), Json.Field("HasSeenInRelicBoard", off)])
            case .quests: .object([Json.Field("HasBeenSeen", off), Json.Field("IsAccepted", off), Json.Field("CompletedCount", none),
                                   Json.Field("IsCompleted", off), Json.Field("WasEverCompleted", off)])
            case .journal: .object([Json.Field("Kills", none), Json.Field("HasBeenSeen", off)])
            }
        }
    }

    init(_ fields: [Json.Field]) {
        self.fields = fields
        places = [:]
        places.reserveCapacity(fields.count)
        for (i, field) in fields.enumerated() where places[field.name] == nil { places[field.name] = i }
        for table in Table.allCases {
            var found: [String: Int] = [:]
            for (i, row) in (self[table.rawValue]?[table.list]?.items ?? []).enumerated() {
                if let name = row["Name"]?.string, found[name] == nil { found[name] = i }
            }
            rows[table] = found
        }
    }

    public subscript(name: String) -> Json? { places[name].map { fields[$0].value } }

    public mutating func set(_ name: String, _ value: Json) {
        if let at = places[name] {
            fields[at].value = value
        } else {
            places[name] = fields.count
            fields.append(Json.Field(name, value))
        }
    }

    mutating func set(_ name: String, _ value: Int) { set(name, self[name]?.replaced(by: value) ?? .int(value)) }
    mutating func set(_ name: String, _ value: Bool) { set(name, .bool(value)) }

    public subscript(table: Table, name: String) -> Json? {
        rows[table]?[name].flatMap { self[table.rawValue]?[table.list]?.items[$0][table.inside] }
    }

    public func names(in table: Table) -> [String] { rows[table].map { Array($0.keys) } ?? [] }

    mutating func change(_ table: Table, _ name: String, _ change: (inout Json) -> Void) {
        if places[table.rawValue] == nil { set(table.rawValue, .object([Json.Field(table.list, .list([]))])) }
        let field = places[table.rawValue]!
        if fields[field].value[table.list] == nil { fields[field].value[table.list] = .list([]) }
        let list = fields[field].value.fields.firstIndex { $0.name == table.list }!
        let row: Int
        if let known = rows[table]?[name] {
            row = known
        } else {
            row = fields[field].value.fields[list].value.items.count
            rows[table, default: [:]][name] = row
            fields[field].value.fields[list].value.items.append(
                .object([Json.Field("Name", .text(name)), Json.Field(table.inside, table.blank)]))
        }
        if fields[field].value.fields[list].value.items[row][table.inside] == nil {
            fields[field].value.fields[list].value.items[row][table.inside] = table.blank
        }
        let inside = fields[field].value.fields[list].value.items[row].fields.firstIndex { $0.name == table.inside }!
        change(&fields[field].value.fields[list].value.items[row].fields[inside].value)
    }
}

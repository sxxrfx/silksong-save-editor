import Core

public struct Dice: RandomNumberGenerator {
    var state: UInt64
    public init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }

    public mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state &* 0x2545_F491_4F6C_DD1D
    }
}

public enum MadeUp {
    public static func save(_ book: Book, progress: Double, seed: UInt64 = 1, scenes: Int = 1500) -> [UInt8] {
        var dice = Dice(seed), fields: [Json.Field] = [], known: Set<String> = []
        func put(_ name: String, _ value: Json) { if known.insert(name).inserted { fields.append(Json.Field(name, value)) } }
        func part(_ range: ClosedRange<Int>) -> Json {
            .int(range.lowerBound + Int((Double(range.count - 1) * progress).rounded(.down)))
        }
        put("LastSetFieldName", .text("geo"))
        put("version", .text("1.1.33339"))
        put("date", .text("24/12/2026"))
        put("openingCreditsPlayed", .bool(true))
        put("playTime", .atom("\(Int(progress * 200_000)).2578125"))
        put("completionPercentage", .int(0))
        put("permadeathMode", .int(0))
        put("geo", .int(Int(progress * 5000) + Int.random(in: 0...200, using: &dice)))
        put("ShellShards", .int(Int.random(in: 0...400, using: &dice)))
        put("maxHealthBase", part(5...10))
        for name in ["maxHealth", "health", "prevHealth"] { put(name, part(5...10)) }
        put("silkMax", part(9...18))
        put("CurrentCrestID", .text("Hunter"))
        put("PreviousCrestID", .text(""))
        put("act2Started", .bool(progress > 0.45))
        for name in ["blackThreadWorld", "act3_wokeUp", "act3_enclaveWakeSceneCompleted"] { put(name, .bool(progress > 0.8)) }
        put("hasSilkSpecial", .bool(progress > 0.1))
        put("scenesVisited", .list((0..<40).map { .text("Scene_\($0)") }))
        put("respawnPosition", .object([Json.Field("x", .atom("123.456001")), Json.Field("y", .atom("-0.5"))]))
        put("environmentScale", .atom("1.0"))
        put("smallestNumber", .atom("1.401298E-45"))
        put("nothing", .atom("null"))

        var lists: [Player.Table: [Json]] = [:]
        func row(_ table: Player.Table, _ inside: String, _ name: String, _ data: [Json.Field]) {
            lists[table, default: []].append(.object([Json.Field("Name", .text(name)), Json.Field(inside, .object(data))]))
        }
        for thing in book.things {
            let done = Double.random(in: 0...1, using: &dice) < progress
            let seen = Double.random(in: 0...1, using: &dice) < max(0.1, progress * 1.1)
            switch thing.kind {
            case .level(let range, let also, _):
                put(thing.id, part(range))
                for name in also { put(name, part(range)) }
            case .flag(let also):
                put(thing.id, .bool(done))
                if let also { put(also, .bool(done)) }
            case .tool(_, let storage, _, let flags):
                for flag in flags { put(flag, .bool(done)) }
                guard done || seen else { continue }
                row(.tools, "Data", thing.id, [
                    Json.Field("IsUnlocked", .bool(done)), Json.Field("IsHidden", .bool(false)), Json.Field("HasBeenSeen", .bool(done)),
                    Json.Field("HasBeenSelected", .bool(done)), Json.Field("AmountLeft", .int(done ? storage : 0))])
            case .refill(let most):
                row(.liquids, "Data", thing.id, [
                    Json.Field("RefillsLeft", .int(done ? most : 0)), Json.Field("SeenEmptyState", .bool(false)), Json.Field("UsedExtra", .bool(false))])
            case .crest(let before, let slots, let locked):
                let has = thing.id == "Hunter" || done && before == nil
                guard has else { continue }
                row(.crests, "Data", thing.id, [
                    Json.Field("IsUnlocked", .bool(true)),
                    Json.Field("Slots", .list(slots.indices.map { i in
                        .object([Json.Field("EquippedTool", .text("")), Json.Field("IsUnlocked", .bool(locked[i] && progress > 0.9))])
                    })),
                    Json.Field("DisplayNewIndicator", .bool(false))])
            case .vest(let field, _):
                put(field, .bool(done))
                row(.extras, "Data", thing.id, [Json.Field("EquippedTool", .text("")), Json.Field("IsUnlocked", .bool(false))])
            case .item(_, let flag), .memento(let flag):
                if let flag { put(flag, .bool(done)) }
                guard done || seen else { continue }
                row(.items, "Data", thing.id, [
                    Json.Field("Amount", .int(done ? 1 : 0)), Json.Field("IsSeenMask", .int(done ? 1 : 0)), Json.Field("AmountWhileHidden", .int(0))])
            case .relic:
                guard seen else { continue }
                row(.relics, "Data", thing.id, [
                    Json.Field("IsCollected", .bool(done)), Json.Field("IsDeposited", .bool(false)), Json.Field("HasSeenInRelicBoard", .bool(false))])
            case .materium:
                guard seen else { continue }
                row(.materium, "Data", thing.id, [Json.Field("IsCollected", .bool(done)), Json.Field("HasSeenInRelicBoard", .bool(false))])
            case .quest:
                guard seen || done else { continue }
                row(.quests, "Data", thing.id, [
                    Json.Field("HasBeenSeen", .bool(true)), Json.Field("IsAccepted", .bool(true)), Json.Field("CompletedCount", .int(0)),
                    Json.Field("IsCompleted", .bool(done)), Json.Field("WasEverCompleted", .bool(done))])
            case .foe(let kills):
                let more = Int.random(in: 0...20, using: &dice)
                guard seen || done else { continue }
                row(.journal, "Record", thing.id, [
                    Json.Field("Kills", .int(done ? kills + more : kills / 2)), Json.Field("HasBeenSeen", .bool(true))])
            default: break
            }
        }
        for table in Player.Table.allCases {
            put(table.rawValue, .object([Json.Field(table == .journal ? "list" : "savedData", .list(lists[table] ?? []))]))
        }
        for i in 0..<400 { put("madeUpValue\(i)", i % 3 == 0 ? .int(i) : i % 3 == 1 ? .bool(i % 2 == 0) : .atom("\(i).5")) }

        var bools: [Json] = [], ints: [Json] = []
        for i in 0..<scenes {
            let place = [Json.Field("SceneName", .text("Scene_\(i % 400)")), Json.Field("ID", .text("Breakable Thing \(i)"))]
            if i % 5 == 0 {
                ints.append(.object(place + [Json.Field("Value", .int(i % 7)), Json.Field("Mutator", .int(0))]))
            } else {
                bools.append(.object(place + [Json.Field("Value", .bool(i % 3 == 0)), Json.Field("Mutator", .int(0))]))
            }
        }
        func list(_ items: [Json]) -> Json { .object([Json.Field("serializedList", .list(items))]) }
        var text: [UInt8] = []
        Json.object([
            Json.Field("playerData", .object(fields)),
            Json.Field("sceneData", .object([
                Json.Field("persistentBools", list(bools)), Json.Field("persistentInts", list(ints)), Json.Field("geoRocks", list([]))])),
        ]).write(to: &text)
        guard let save = try? Save(text: text, wrapped: true) else { return text }
        var player = save.player
        book.set(.field("completionPercentage"), to: .text(String(book.completion(of: player))), in: &player)
        return save.text(with: player)
    }
}

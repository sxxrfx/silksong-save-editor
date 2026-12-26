public enum Key: Hashable, Sendable {
    case thing(Int)
    case slot(crest: Int, Int)
    case open(crest: Int, Int)
    case worn
    case field(String)
}

public enum Value: Hashable, Sendable {
    case number(Int)
    case text(String)

    public var number: Int { if case .number(let number) = self { number } else { 0 } }
    public var text: String { if case .text(let text) = self { text } else { "" } }
}

extension Book {
    public func number(_ i: Int, in player: Player) -> Int {
        let thing = things[i], id = thing.id
        func on(_ yes: Bool?) -> Int { yes == true ? 1 : 0 }
        switch thing.kind {
        case .level, .count, .shards, .steel: return player[id]?.int ?? 0
        case .flag: return on(player[id]?.truth)
        case .act: return on(player["blackThreadWorld"]?.truth) == 1 ? 2 : on(player["act2Started"]?.truth)
        case .time: return max(0, player["playTime"]?.int ?? 0) / 60
        case .tool(_, _, _, let flags): return on(owned(id, flags, in: player))
        case .carry: return player[.tools, id]?["AmountLeft"]?.int ?? 0
        case .refill: return player[.liquids, id]?["RefillsLeft"]?.int ?? 0
        case .crest: return on(player[.crests, id]?["IsUnlocked"]?.truth)
        case .vest(let field, _): return on(player[field]?.truth)
        case .item: return player[.items, id]?["Amount"]?.int ?? 0
        case .memento:
            if player[.mementos, id]?["IsDeposited"]?.truth == true { return 2 }
            return (player[.items, id]?["Amount"]?.int ?? 0) > 0 ? 1 : 0
        case .relic: return on(player[.relics, id]?["IsCollected"]?.truth) + on(player[.relics, id]?["IsDeposited"]?.truth)
        case .materium: return on(player[.materium, id]?["IsCollected"]?.truth)
        case .quest:
            let quest = player[.quests, id]
            return quest?["IsCompleted"]?.truth == true ? 2 : on(quest?["IsAccepted"]?.truth)
        case .foe: return player[.journal, id]?["Kills"]?.int ?? 0
        }
    }

    private func owned(_ id: String, _ flags: [String], in player: Player) -> Bool {
        player[.tools, id]?["IsUnlocked"]?.truth == true || !flags.isEmpty && flags.allSatisfy { player[$0]?.truth == true }
    }

    public func value(_ key: Key, in player: Player) -> Value {
        switch key {
        case .thing(let i): return .number(number(i, in: player))
        case .worn: return .text(player["CurrentCrestID"]?.string ?? "")
        case .field(let name): return .text(player[name].map(raw) ?? "")
        case .slot(let crest, let i):
            if case .vest = things[crest].kind { return .text(player[.extras, things[crest].id]?["EquippedTool"]?.string ?? "") }
            return .text(slot(crest, i, in: player)?["EquippedTool"]?.string ?? "")
        case .open(let crest, let i):
            guard case .crest(_, _, let locked) = things[crest].kind else { return .number(number(crest, in: player)) }
            return .number(!locked[i] || slot(crest, i, in: player)?["IsUnlocked"]?.truth == true ? 1 : 0)
        }
    }

    private func raw(_ json: Json) -> String {
        if let text = json.string { return text }
        if case .atom(let raw) = json { return raw }
        return ""
    }

    private func slot(_ crest: Int, _ i: Int, in player: Player) -> Json? {
        guard let slots = player[.crests, things[crest].id]?["Slots"]?.items, slots.indices.contains(i) else { return nil }
        return slots[i]
    }

    /// Which tools fit in each slot: 0 Attack, 1 Defend, 2 Explore, 3 Silk Skills.
    public func slots(of crest: Int) -> [Int] {
        switch things[crest].kind {
        case .crest(_, let slots, _): slots
        case .vest(_, let type): [type]
        default: []
        }
    }

    /// The most the game lets Hornet have, where that is known.
    public func limit(_ i: Int, in player: Player) -> Int? {
        let pouch = max(0, player["ToolPouchUpgrades"]?.int ?? 0)
        switch things[i].kind {
        case .level(let range, _, _): return range.upperBound
        case .count(let max), .refill(let max): return max
        case .shards: return 400 + 100 * pouch
        case .carry(let storage): return storage + storage * pouch / 4
        case .item(let max, _): return max
        default: return nil
        }
    }

    public func set(_ key: Key, to value: Value, in player: inout Player) {
        switch key {
        case .thing(let i): set(i, to: value.number, in: &player)
        case .worn: wear(value.text, in: &player)
        case .field(let name): set(field: name, to: value.text, in: &player)
        case .slot(let crest, let i): put(value.text, in: crest, slot: i, &player)
        case .open(let crest, let i):
            guard case .crest = things[crest].kind else { return set(crest, to: value.number, in: &player) }
            change(crest, slot: i, in: &player) {
                $0["IsUnlocked"] = .bool(value.number > 0)
                if value.number == 0 { $0["EquippedTool"] = .text("") }
            }
        }
    }

    private func set(_ i: Int, to value: Int, in player: inout Player) {
        let thing = things[i], id = thing.id, value = min(max(value, thing.range.lowerBound), thing.range.upperBound)
        let on = value > 0
        switch thing.kind {
        case .level(_, let also, _):
            player.set(id, value)
            for field in also { player.set(field, value) }
        case .count, .shards, .steel: player.set(id, value)
        case .flag(let also):
            player.set(id, on)
            if let also { player.set(also, things.contains { $0.kind == thing.kind && player[$0.id]?.truth == true }) }
        case .act:
            player.set("act2Started", value >= 1)
            for field in ["blackThreadWorld", "act3_wokeUp", "act3_enclaveWakeSceneCompleted"] { player.set(field, value == 2) }
        case .time: player.set("playTime", .atom("\(value * 60).0"))
        case .tool(let type, let storage, _, let flags):
            on ? give(tool: id, type, storage, flags, &player) : take(tool: id, flags, &player)
        case .carry: player.change(.tools, id) { $0["AmountLeft"] = .int(value) }
        case .refill: player.change(.liquids, id) { $0["RefillsLeft"] = .int(value) }
        case .crest: on ? give(crest: i, &player) : take(crest: i, &player)
        case .vest(let field, _):
            player.set(field, on)
            if !on, player[.extras, id] != nil { player.change(.extras, id) { $0["EquippedTool"] = .text("") } }
        case .item(_, let flag):
            hold(id, value, &player)
            if on, let flag { player.set(flag, true) }
        case .memento(let flag):
            hold(id, value == 1 ? 1 : 0, &player)
            if value == 2 || player[.mementos, id] != nil {
                player.change(.mementos, id) { $0["IsDeposited"] = .bool(value == 2) }
            }
            if on, let flag { player.set(flag, true) }
        case .relic:
            player.change(.relics, id) {
                $0["IsCollected"] = .bool(on)
                $0["IsDeposited"] = .bool(value == 2)
            }
        case .materium: player.change(.materium, id) { $0["IsCollected"] = .bool(on) }
        case .quest:
            player.change(.quests, id) {
                for field in ["HasBeenSeen", "IsAccepted"] { $0[field] = .bool(on) }
                for field in ["IsCompleted", "WasEverCompleted"] { $0[field] = .bool(value == 2) }
            }
        case .foe:
            player.change(.journal, id) {
                $0["Kills"] = .int(value)
                if !on { $0["HasBeenSeen"] = .bool(false) }
            }
        }
    }

    private func hold(_ id: String, _ amount: Int, _ player: inout Player) {
        guard amount > 0 || player[.items, id] != nil else { return }
        player.change(.items, id) {
            $0["Amount"] = .int(amount)
            $0["IsSeenMask"] = .int(amount > 0 ? max(1, $0["IsSeenMask"]?.int ?? 0) : 0)
        }
    }

    private func give(tool id: String, _ type: Int, _ storage: Int, _ flags: [String], _ player: inout Player) {
        let room = storage + storage * max(0, player["ToolPouchUpgrades"]?.int ?? 0) / 4
        player.change(.tools, id) {
            $0["IsUnlocked"] = .bool(true)
            $0["IsHidden"] = .bool(false)
            $0["HasBeenSeen"] = .bool(true)
            $0["AmountLeft"] = .int(max(room, $0["AmountLeft"]?.int ?? 0))
        }
        for flag in flags { player.set(flag, true) }
        if type == 3 { player.set("hasSilkSpecial", true) }
    }

    private func take(tool id: String, _ flags: [String], _ player: inout Player) {
        player.change(.tools, id) { $0["IsUnlocked"] = .bool(false) }
        for flag in flags { player.set(flag, false) }
        for crest in player.names(in: .crests) { clear(id, from: crest, &player) }
        for extra in player.names(in: .extras) where player[.extras, extra]?["EquippedTool"]?.string == id {
            player.change(.extras, extra) { $0["EquippedTool"] = .text("") }
        }
    }

    private func clear(_ tool: String, from crest: String, _ player: inout Player) {
        guard let slots = player[.crests, crest]?["Slots"]?.items,
              slots.contains(where: { $0["EquippedTool"]?.string == tool }) else { return }
        player.change(.crests, crest) {
            $0["Slots"] = .list(slots.map { slot in
                var slot = slot
                if slot["EquippedTool"]?.string == tool { slot["EquippedTool"] = .text("") }
                return slot
            })
        }
    }

    /// The slots a crest starts with: those of the crest before it, or empty ones.
    private func fillSlots(of crest: Int, _ player: inout Player) {
        guard case .crest(let before, let slots, _) = things[crest].kind,
              (player[.crests, things[crest].id]?["Slots"]?.items ?? []).count < slots.count else { return }
        let empty = Json.object([Json.Field("EquippedTool", .text("")), Json.Field("IsUnlocked", .bool(false))])
        let own = player[.crests, things[crest].id]?["Slots"]?.items ?? []
        let old = own.isEmpty ? before.flatMap { player[.crests, $0]?["Slots"]?.items } ?? [] : own
        player.change(.crests, things[crest].id) {
            $0["Slots"] = .list(slots.indices.map { $0 < old.count ? old[$0] : empty })
        }
    }

    private func change(_ crest: Int, slot: Int, in player: inout Player, _ change: (inout Json) -> Void) {
        fillSlots(of: crest, &player)
        player.change(.crests, things[crest].id) {
            guard var slots = $0["Slots"]?.items, slots.indices.contains(slot) else { return }
            change(&slots[slot])
            $0["Slots"] = .list(slots)
        }
    }

    private func give(crest: Int, _ player: inout Player) {
        guard case .crest(let before, _, _) = things[crest].kind else { return }
        if let before, let i = self["crest:" + before], number(i, in: player) == 0 { give(crest: i, &player) }
        fillSlots(of: crest, &player)
        player.change(.crests, things[crest].id) {
            $0["IsUnlocked"] = .bool(true)
            $0["DisplayNewIndicator"] = .bool(true)
        }
        if let before, player["CurrentCrestID"]?.string == before { player.set("CurrentCrestID", .text(things[crest].id)) }
    }

    private func take(crest: Int, _ player: inout Player) {
        let id = things[crest].id
        guard case .crest(let before, _, _) = things[crest].kind else { return }
        for (i, later) in things.enumerated() {
            if case .crest(before: id, _, _) = later.kind, number(i, in: player) == 1 { take(crest: i, &player) }
        }
        player.change(.crests, id) { $0["IsUnlocked"] = .bool(false) }
        if player["CurrentCrestID"]?.string == id {
            let next = before ?? "Hunter"
            player.set("CurrentCrestID", .text(next))
            if let i = self["crest:" + next] {
                fillSlots(of: i, &player)
                player.change(.crests, next) { $0["IsUnlocked"] = .bool(true) }
            }
        }
        if player["PreviousCrestID"]?.string == id { player.set("PreviousCrestID", .text("")) }
    }

    private func wear(_ id: String, in player: inout Player) {
        guard let old = player["CurrentCrestID"]?.string, old != id else { return }
        player.set("PreviousCrestID", .text(old))
        player.set("CurrentCrestID", .text(id))
    }

    private func put(_ tool: String, in crest: Int, slot: Int, _ player: inout Player) {
        let isVest = if case .vest = things[crest].kind { true } else { false }
        let worn = player["CurrentCrestID"]?.string ?? ""
        if !tool.isEmpty {
            // Hornet can only carry a tool once.
            if isVest || things[crest].id == worn {
                clear(tool, from: worn, &player)
                for extra in player.names(in: .extras) where player[.extras, extra]?["EquippedTool"]?.string == tool {
                    player.change(.extras, extra) { $0["EquippedTool"] = .text("") }
                }
            } else {
                clear(tool, from: things[crest].id, &player)
            }
        }
        if isVest {
            player.change(.extras, things[crest].id) { $0["EquippedTool"] = .text(tool) }
        } else {
            change(crest, slot: slot, in: &player) { $0["EquippedTool"] = .text(tool) }
        }
    }

    /// Without the percentage, because it is worked out from the others.
    public func fields(in player: Player) -> [String] {
        player.fields.compactMap { field in
            guard case .atom = field.value, thing(field: field.name) == nil, !["CurrentCrestID", "completionPercentage"].contains(field.name) else { return nil }
            return field.name
        }
    }

    /// Text stays the way it is in the file, so `\"` stays `\"`.
    public func fitting(_ text: String, for name: String, in player: Player) -> String? {
        guard let old = player[name], case .atom(let raw) = old else { return nil }
        if old.string != nil { return Json.fitsInQuotes(text) ? text : Json.text(text).string }
        let text = text.lowercased()
        if raw == "true" || raw == "false" {
            return ["true", "on", "yes", "1"].contains(text) ? "true" : ["false", "off", "no", "0"].contains(text) ? "false" : nil
        }
        if raw.contains(".") {
            guard let number = Double(text), number.isFinite, abs(number) < 1e15 else { return nil }
            return number == number.rounded() ? "\(Int(number)).0" : "\(number)"
        }
        return Int32(text).map { String($0) }
    }

    private func set(field name: String, to text: String, in player: inout Player) {
        guard let old = player[name], let fitting = fitting(text, for: name, in: player) else { return }
        player.set(name, .atom(old.string == nil ? fitting : "\"\(fitting)\""))
    }

    /// The percentage the game shows on the save slot.
    public func completion(of player: Player) -> Int {
        var tools: Set<String> = [], done = -1
        for thing in things {
            switch thing.kind {
            case .tool(_, _, let counted?, let flags):
                if owned(thing.id, flags, in: player), player[.tools, thing.id]?["IsHidden"]?.truth != true { tools.insert(counted) }
            case .crest(before: nil, _, _):
                let crest = player[.crests, thing.id]
                if crest?["IsUnlocked"]?.truth == true, crest?["IsHidden"]?.truth != true { done += 1 }
            default: break
            }
        }
        done = max(0, done) + tools.count
        for field in ["nailUpgrades", "ToolKitUpgrades", "ToolPouchUpgrades", "silkRegenMax"] { done += player[field]?.int ?? 0 }
        if let masks = player["maxHealthBase"]?.int { done += masks - 5 }
        if let silk = player["silkMax"]?.int { done += silk - 9 }
        for field in ["upgradedSeafarerCrest", "hasNeedolin", "hasDash", "hasWalljump", "hasHarpoonDash", "hasSuperJump",
                      "hasChargeSlash", "HasBoundCrestUpgrader"] where player[field]?.truth == true { done += 1 }
        if (player[.items, "White Flower"]?["Amount"]?.int ?? 0) > 0 { done += 1 }
        return done
    }
}

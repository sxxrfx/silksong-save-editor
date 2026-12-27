import Core

private func draft(_ progress: Double = 0.4, seed: UInt64 = 3) -> Draft {
    Draft(try! Save(text: MadeUp.save(book, progress: progress, seed: seed, scenes: 5), wrapped: true), book)
}

extension Draft {
    fileprivate mutating func set(_ key: String, _ value: Int) { apply([(.thing(thing(key)), .number(value))], key) }
    fileprivate func number(_ key: String) -> Int { sheet[thing(key)] }
    fileprivate var written: Player { try! Save(text: text, wrapped: true).player }
}

func ruleTests() {
    test("rules: the book is whole") {
        expect(book.things.count == 864)
        expect(book.sections.map(\.name) == ["Hornet", "Tools", "Crests", "Items", "Wishes", "Journal", "Travel", "Bosses"])
        expect(Set(book.things.map(\.key)).count == 864)
        expect(book.things.allSatisfy { !$0.pictures.isEmpty })
    }

    // Each thing at its lowest, its goal and its top, in an empty, a half and a full save. Several share one written file.
    // What a later one of them changes again is written alone. The first crest can't go, because Hornet always wears one.
    test("rules: everything can be set, written and taken back", [0, 0.5, 1].flatMap { progress in (0..<8).map { (progress, $0) } }) { (progress, part) in
        let start = draft(progress)
        func tryOut(_ edits: ArraySlice<(i: Int, value: Int)>) {
            var draft = start, seen: [Sheet] = [], again: [(i: Int, value: Int)] = []
            for (i, value) in edits {
                guard draft.sheet[i] != value else { again.append((i, value)); continue }
                seen.append(draft.sheet)
                draft.apply([(.thing(i), .number(value))], book.things[i].name)
                expect(draft.sheet[i] == value && draft.changes.contains(.thing(i)), "\(book.things[i].key) to \(value)")
            }
            let back = Sheet(draft.written, book)
            expect(back == draft.sheet, "\(edits.map { "\(book.things[$0.i].key) to \($0.value)" }) is \(back.differences(from: draft.sheet)) after writing")
            again += edits.filter { back[$0.i] != $0.value }
            for old in seen.reversed() { draft.undo(); expect(draft.sheet == old, "undo") }
            expect(draft.text == start.base.text)
            if edits.count > 1 { for one in again { tryOut([one]) } }
        }
        let things = book.things.indices.filter { $0 % 8 == part && book.things[$0].key != "crest:Hunter" }
        func values(_ i: Int) -> [Int] {
            let thing = book.things[i], range = thing.range, all = [range.lowerBound, thing.goal ?? range.lowerBound, min(range.upperBound, range.lowerBound + 40)]
            return all.indices.map { all[..<$0].contains(all[$0]) || all[$0] == start.sheet[i] ? -1 : all[$0] }
        }
        for which in 0...2 {
            let edits = things.map { (i: $0, value: values($0)[which]) }.filter { $0.value >= 0 }
            for at in stride(from: 0, to: edits.count, by: 12) { tryOut(edits[at..<min(at + 12, edits.count)]) }
        }
    }

    test("rules: masks are set in all four places") {
        var draft = draft()
        draft.set("level:maxHealthBase", 10)
        for field in ["maxHealthBase", "maxHealth", "health", "prevHealth"] { expect(draft.written[field]?.int == 10) }
        draft.set("level:maxHealthBase", 99)
        expect(draft.number("level:maxHealthBase") == 10)
    }

    test("rules: a tool is filled to what the pouch holds") {
        for (pouch, pins) in [12, 15, 18, 21, 24].enumerated() {
            var draft = draft(0)
            draft.apply([(.thing(thing("level:ToolPouchUpgrades")), .number(pouch)), (.thing(thing("tool:Straight Pin")), .number(1))], "")
            expect(draft.written[.tools, "Straight Pin"]?["AmountLeft"]?.int == pins)
            expect(book.limit(thing("carry:Straight Pin"), in: draft.now) == pins)
            expect(book.limit(thing("shards:ShellShards"), in: draft.now) == 400 + 100 * pouch)
        }
    }

    test("rules: a number is written the way the old one was", ["5", "5.0"]) { old in
        let save = try! Save(text: Array("{\"playerData\":{\"silkMax\":9,\"geo\":\(old)},\"sceneData\":{}}".utf8), wrapped: false)
        var draft = Draft(save, book)
        draft.set("count:geo", 7)
        let text = String(decoding: draft.text, as: UTF8.self)
        expect(text.contains("\"geo\":\(old.replacingOccurrences(of: "5", with: "7", options: .anchored))"), text)
    }

    test("rules: a silk skill also sets its flag") {
        var draft = draft(0)
        draft.set("tool:Silk Spear", 1)
        expect(draft.written["hasNeedleThrow"]?.truth == true)
        expect(draft.written["hasSilkSpecial"]?.truth == true)
        draft.set("tool:Silk Spear", 0)
        expect(draft.written["hasNeedleThrow"]?.truth == false)
        expect(draft.changes.isEmpty)
    }

    test("rules: a later crest brings the ones before it") {
        var draft = draft(0)
        expect(draft.sheet.worn == "Hunter")
        draft.apply([(.slot(crest: thing("crest:Hunter"), 0), .text("Silk Spear"))], "")
        draft.set("crest:Hunter_v3", 1)
        expect(draft.number("crest:Hunter_v2") == 1)
        expect(draft.sheet.worn == "Hunter_v3")
        expect(draft.sheet[.slot(crest: thing("crest:Hunter_v3"), 0)] == .text("Silk Spear"))
        draft.set("crest:Hunter_v2", 0)
        expect(draft.number("crest:Hunter_v3") == 0)
        expect(draft.sheet.worn == "Hunter")
        expect(draft.number("crest:Hunter") == 1)
    }

    test("rules: taking the worn crest puts on another") {
        var draft = draft(1)
        draft.apply([(.worn, .text("Reaper"))], "")
        expect(draft.written["PreviousCrestID"]?.string == "Hunter")
        draft.set("crest:Reaper", 0)
        expect(draft.sheet.worn == "Hunter")
    }

    test("rules: a tool is only in one slot") {
        var draft = draft(1)
        let hunter = thing("crest:Hunter"), pin = Value.text("Straight Pin")
        draft.apply([(.slot(crest: hunter, 1), pin)], "")
        draft.apply([(.slot(crest: hunter, 2), pin)], "")
        expect(draft.sheet[.slot(crest: hunter, 1)] == .text(""))
        expect(draft.sheet[.slot(crest: hunter, 2)] == pin)
        draft.set("tool:Straight Pin", 0)
        expect(draft.sheet[.slot(crest: hunter, 2)] == .text(""))
    }

    test("rules: closed slots can be opened") {
        var draft = draft(0.5)
        let hunter = thing("crest:Hunter")
        expect(draft.sheet[.open(crest: hunter, 0)] == .number(1))
        expect(draft.sheet[.open(crest: hunter, 4)] == .number(0))
        draft.apply([(.open(crest: hunter, 4), .number(1))], "")
        expect(draft.written[.crests, "Hunter"]?["Slots"]?.items[4]["IsUnlocked"]?.truth == true)
        expect(draft.changes == [.open(crest: hunter, 4)])
    }

    test("rules: a memento is held or on show but never both") {
        var draft = draft(0)
        for value in [1, 2, 1, 2, 0] {
            draft.set("memento:Flower Heart", value)
            let held = draft.written[.items, "Flower Heart"]?["Amount"]?.int ?? 0
            let shown = draft.written[.mementos, "Flower Heart"]?["IsDeposited"]?.truth ?? false
            expect((held, shown) == (value == 1 ? 1 : 0, value == 2))
        }
    }

    test("rules: a wish taken back leaves no trace") {
        var draft = draft(0)
        let i = book.things.firstIndex { $0.kind == .quest }!, id = book.things[i].id
        func flags() -> [Bool] {
            ["HasBeenSeen", "IsAccepted", "IsCompleted", "WasEverCompleted"].map { draft.now[.quests, id]?[$0]?.truth ?? false }
        }
        for (value, expected) in [(2, [true, true, true, true]), (1, [true, true, false, false]), (0, [false, false, false, false])] {
            draft.apply([(.thing(i), .number(value))], "")
            expect(flags() == expected)
        }
    }

    /// The game opens these two slots with a field of their own, and leaves the row's own flag off.
    test("rules: the vesticrest opens as the game does it") {
        var draft = draft(0)
        let i = thing("vest:Defend1"), tool = book.things.first { if case .tool(1, _, _, _) = $0.kind { true } else { false } }!
        draft.apply([(.thing(i), .number(1)), (.slot(crest: i, 0), .text(tool.id))], "")
        expect(draft.now["UnlockedExtraBlueSlot"]?.truth == true)
        expect(draft.now[.extras, "Defend1"]?["EquippedTool"]?.string == tool.id)
        expect(draft.now[.extras, "Defend1"]?["IsUnlocked"]?.truth == false)
        draft.apply([(.thing(i), .number(0))], "")
        expect(draft.now[.extras, "Defend1"]?["EquippedTool"]?.string == "")
    }

    test("rules: the last marker takes the markers away") {
        var draft = draft(0)
        for (key, value, any) in [("flag:hasMarker_a", 1, true), ("flag:hasMarker_b", 1, true), ("flag:hasMarker_a", 0, true), ("flag:hasMarker_b", 0, false)] {
            draft.set(key, value)
            expect(draft.now["hasMarker"]?.truth == any)
        }
    }

    test("rules: the act is four flags") {
        var draft = draft(0)
        for value in [2, 1, 0] {
            draft.set("act:act", value)
            expect(draft.written["act2Started"]?.truth == (value >= 1))
            expect(draft.written["blackThreadWorld"]?.truth == (value == 2))
            expect(draft.written["act3_wokeUp"]?.truth == (value == 2))
        }
    }

    /// 107, because Sea of Sorrow adds a crest and tools on top of the first hundred.
    test("rules: everything is more than a hundred percent") {
        var draft = draft(0)
        draft.apply(draft.missing(in: book.things.indices), "everything")
        expect(draft.missing(in: book.things.indices).isEmpty)
        expect(draft.sheet.completion == 107)
        expect(draft.written["completionPercentage"]?.int == 107)
    }

    test("rules: a field takes only what fits") {
        let draft = draft()
        expect(book.fitting("12", for: "madeUpValue0", in: draft.now) == "12")
        expect(book.fitting("twelve", for: "madeUpValue0", in: draft.now) == nil)
        expect(book.fitting("99999999999", for: "madeUpValue0", in: draft.now) == nil)
        expect(book.fitting("on", for: "madeUpValue1", in: draft.now) == "true")
        expect(book.fitting("5", for: "madeUpValue2", in: draft.now) == "5.0")
        expect(book.fitting("a \"b\"", for: "version", in: draft.now) == "a \\\"b\\\"")
        var quoted = draft
        quoted.apply([(.field("version"), .text(book.fitting("a \"b\" \\", for: "version", in: draft.now)!))], "x")
        expect(quoted.written["version"] == .text("a \"b\" \\"))
        expect(!book.fields(in: draft.now).contains("completionPercentage"), "it is worked out, so nobody can set it")
        expect(book.fitting("1", for: "scenesVisited", in: draft.now) == nil)
        expect(book.fitting("1", for: "noSuchField", in: draft.now) == nil)
    }
}

func changeTests() {
    test("changes: undo and redo go through every step") {
        var draft = draft(), seen = [draft.sheet], dice = Dice(5)
        for step in 0..<40 {
            let i = Int.random(in: book.things.indices, using: &dice), range = book.things[i].range
            draft.apply([(.thing(i), .number(Int.random(in: range.lowerBound...min(range.upperBound, range.lowerBound + 50), using: &dice)))], "\(step)")
            if draft.sheet != seen.last { seen.append(draft.sheet) }
        }
        for old in seen.dropLast().reversed() { draft.undo(); expect(draft.sheet.differences(from: old) == []) }
        expect(draft.undo() == nil)
        expect(draft.text == draft.base.text)
        for new in seen.dropFirst() { draft.redo(); expect(draft.sheet.differences(from: new) == []) }
        expect(draft.redo() == nil)
    }

    test("changes: redo goes on where drop all started") {
        var draft = draft()
        for number in [5, 7, 9] { draft.apply([(.thing(thing("count:geo")), .number(number))], "\(number)") }
        draft.undo()
        draft.dropAll()
        expect([draft.redo(), draft.redo(), draft.redo(), draft.redo()] == ["5", "7", "9", nil])
    }

    test("changes: a new change leaves nothing to redo") {
        var draft = draft()
        for number in [5, 7] { draft.set("count:geo", number) }
        draft.undo()
        draft.set("shards:ShellShards", 3)
        expect(draft.redo() == nil)
        expect(draft.number("count:geo") == 5)
    }

    test("changes: later edits in one step win") {
        var draft = draft()
        let geo = thing("count:geo"), old = draft.sheet[geo]
        draft.apply([(.thing(geo), .number(old + 1)), (.thing(geo), .number(old))], "x")
        expect(draft.sheet[geo] == old)
        draft.apply([(.thing(geo), .number(old + 1)), (.thing(geo), .number(old)), (.thing(geo), .number(old + 2))], "x")
        expect(draft.sheet[geo] == old + 2)
    }

    test("changes: changes move onto a newer save") {
        var draft = draft(0.4, seed: 3)
        draft.set("count:geo", 50000)
        draft.set("tool:Straight Pin", 1 - draft.number("tool:Straight Pin"))
        let pin = draft.number("tool:Straight Pin")
        let newer = try! Save(text: MadeUp.save(book, progress: 0.6, seed: 9, scenes: 6), wrapped: true)
        draft.move(onto: newer)
        expect(draft.number("count:geo") == 50000)
        expect(draft.number("tool:Straight Pin") == pin)
        expect(draft.number("level:maxHealthBase") == Sheet(newer.player, book)[thing("level:maxHealthBase")])
        draft.dropAll()
        expect(draft.text == newer.text)
    }

    test("changes: a change the other way round is no change") {
        var draft = draft()
        let old = draft.number("count:geo")
        draft.set("count:geo", 7)
        draft.set("count:geo", old)
        expect(draft.changes.isEmpty)
        expect(draft.text == draft.base.text)
    }
}

func findTests() {
    test("find: names come before texts") {
        expect(book.find("rosaries").first == thing("count:geo"))
        expect(book.find("swift").first == thing("flag:hasDash"))
        expect(book.find("drifter's").first == thing("flag:hasBrolly"))
        expect(book.find("").isEmpty)
        expect(book.find("no such thing at all").isEmpty)
    }

    test("find: a number after a name sets it") {
        expect(book.command("rosaries 50,000")! == (thing("count:geo"), 50000))
        expect(book.command("Rosaries 1.5k")! == (thing("count:geo"), 1500))
        expect(book.command("masks 99")! == (thing("level:maxHealthBase"), 10))
        expect(book.command("rosaries -5") == nil)
        expect(book.command("rosaries 8.9") == nil)
        expect(book.command("rosaries 8.9k")! == (thing("count:geo"), 8900))
        expect(book.command("rosaries") == nil)
        expect(book.nearest("rosarys", ["Rosaries", "Masks"]) == "Rosaries")
        expect(book.nearest("xyz", ["Rosaries", "Masks"]) == nil)
    }
}

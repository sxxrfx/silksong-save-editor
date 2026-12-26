import Core
import MadeUp
import Testing

private func draft(_ progress: Double = 0.4, seed: UInt64 = 3) -> Draft {
    Draft(try! Save(text: MadeUp.save(book, progress: progress, seed: seed, scenes: 5), wrapped: true), book)
}

private func thing(_ key: String) -> Int { book[key]! }

extension Draft {
    fileprivate mutating func set(_ key: String, _ value: Int) { apply([(.thing(thing(key)), .number(value))], key) }
    fileprivate func number(_ key: String) -> Int { sheet[thing(key)] }
    fileprivate var written: Player { try! Save(text: text, wrapped: true).player }
}

@Suite struct Rules {
    @Test func theBookIsWhole() {
        #expect(book.things.count == 864)
        #expect(book.sections.map(\.name) == ["Hornet", "Tools", "Crests", "Items", "Wishes", "Journal", "Travel", "Bosses"])
        #expect(Set(book.things.map(\.key)).count == 864)
        #expect(book.things.allSatisfy { !$0.pictures.isEmpty })
    }

    @Test(arguments: [0, 0.5, 1]) func everythingCanBeSetAndTakenBack(progress: Double) {
        let start = draft(progress)
        // The first crest can't go, because Hornet always wears one.
        for (i, thing) in book.things.enumerated() where thing.key != "crest:Hunter" {
            let range = thing.range, top = min(range.upperBound, range.lowerBound + 40)
            for value in Set([range.lowerBound, thing.goal ?? range.lowerBound, top]) where value != start.sheet[i] {
                var draft = start
                draft.apply([(.thing(i), .number(value))], thing.name)
                #expect(draft.sheet[i] == value, "\(thing.key) to \(value)")
                #expect(Sheet(draft.written, book) == draft.sheet, "\(thing.key) after writing")
                #expect(draft.changes.contains(.thing(i)))
                draft.undo()
                #expect(draft.sheet == start.sheet)
                #expect(draft.text == start.base.text)
            }
        }
    }

    @Test func masksAreSetInAllFourPlaces() {
        var draft = draft()
        draft.set("level:maxHealthBase", 10)
        for field in ["maxHealthBase", "maxHealth", "health", "prevHealth"] { #expect(draft.written[field]?.int == 10) }
        draft.set("level:maxHealthBase", 99)
        #expect(draft.number("level:maxHealthBase") == 10)
    }

    @Test func aToolIsFilledToWhatThePouchHolds() {
        var draft = draft(0)
        draft.apply([(.thing(thing("level:ToolPouchUpgrades")), .number(4)), (.thing(thing("tool:Straight Pin")), .number(1))], "")
        #expect(draft.written[.tools, "Straight Pin"]?["AmountLeft"]?.int == 24)
        #expect(book.limit(thing("carry:Straight Pin"), in: draft.now) == 24)
        #expect(book.limit(thing("shards:ShellShards"), in: draft.now) == 800)
    }

    @Test func aSilkSkillAlsoSetsItsFlag() {
        var draft = draft(0)
        draft.set("tool:Silk Spear", 1)
        #expect(draft.written["hasNeedleThrow"]?.truth == true)
        #expect(draft.written["hasSilkSpecial"]?.truth == true)
        draft.set("tool:Silk Spear", 0)
        #expect(draft.written["hasNeedleThrow"]?.truth == false)
        #expect(draft.changes.isEmpty)
    }

    @Test func aLaterCrestBringsTheOnesBeforeIt() {
        var draft = draft(0)
        #expect(draft.sheet.worn == "Hunter")
        draft.apply([(.slot(crest: thing("crest:Hunter"), 0), .text("Silk Spear"))], "")
        draft.set("crest:Hunter_v3", 1)
        #expect(draft.number("crest:Hunter_v2") == 1)
        #expect(draft.sheet.worn == "Hunter_v3")
        #expect(draft.sheet[.slot(crest: thing("crest:Hunter_v3"), 0)] == .text("Silk Spear"))
        draft.set("crest:Hunter_v2", 0)
        #expect(draft.number("crest:Hunter_v3") == 0)
        #expect(draft.sheet.worn == "Hunter")
        #expect(draft.number("crest:Hunter") == 1)
    }

    @Test func takingTheWornCrestPutsOnAnother() {
        var draft = draft(1)
        draft.apply([(.worn, .text("Reaper"))], "")
        #expect(draft.written["PreviousCrestID"]?.string == "Hunter")
        draft.set("crest:Reaper", 0)
        #expect(draft.sheet.worn == "Hunter")
    }

    @Test func aToolIsOnlyInOneSlot() {
        var draft = draft(1)
        let hunter = thing("crest:Hunter"), pin = Value.text("Straight Pin")
        draft.apply([(.slot(crest: hunter, 1), pin)], "")
        draft.apply([(.slot(crest: hunter, 2), pin)], "")
        #expect(draft.sheet[.slot(crest: hunter, 1)] == .text(""))
        #expect(draft.sheet[.slot(crest: hunter, 2)] == pin)
        draft.set("tool:Straight Pin", 0)
        #expect(draft.sheet[.slot(crest: hunter, 2)] == .text(""))
    }

    @Test func closedSlotsCanBeOpened() {
        var draft = draft(0.5)
        let hunter = thing("crest:Hunter")
        #expect(draft.sheet[.open(crest: hunter, 0)] == .number(1))
        #expect(draft.sheet[.open(crest: hunter, 4)] == .number(0))
        draft.apply([(.open(crest: hunter, 4), .number(1))], "")
        #expect(draft.written[.crests, "Hunter"]?["Slots"]?.items[4]["IsUnlocked"]?.truth == true)
        #expect(draft.changes == [.open(crest: hunter, 4)])
    }

    @Test func aMementoIsHeldOrOnShowButNeverBoth() {
        var draft = draft(0)
        for value in [1, 2, 1, 2, 0] {
            draft.set("memento:Flower Heart", value)
            let held = draft.written[.items, "Flower Heart"]?["Amount"]?.int ?? 0
            let shown = draft.written[.mementos, "Flower Heart"]?["IsDeposited"]?.truth ?? false
            #expect((held, shown) == (value == 1 ? 1 : 0, value == 2))
        }
    }

    @Test func aWishTakenBackLeavesNoTrace() {
        var draft = draft(0)
        let i = book.things.firstIndex { $0.kind == .quest }!, id = book.things[i].id
        func flags() -> [Bool] {
            ["HasBeenSeen", "IsAccepted", "IsCompleted", "WasEverCompleted"].map { draft.now[.quests, id]?[$0]?.truth ?? false }
        }
        for (value, expected) in [(2, [true, true, true, true]), (1, [true, true, false, false]), (0, [false, false, false, false])] {
            draft.apply([(.thing(i), .number(value))], "")
            #expect(flags() == expected)
        }
    }

    /// The game opens these two slots with a field of their own, and leaves the row's own flag off.
    @Test func theVesticrestOpensAsTheGameDoesIt() {
        var draft = draft(0)
        let i = thing("vest:Defend1"), tool = book.things.first { if case .tool(1, _, _, _) = $0.kind { true } else { false } }!
        draft.apply([(.thing(i), .number(1)), (.slot(crest: i, 0), .text(tool.id))], "")
        #expect(draft.now["UnlockedExtraBlueSlot"]?.truth == true)
        #expect(draft.now[.extras, "Defend1"]?["EquippedTool"]?.string == tool.id)
        #expect(draft.now[.extras, "Defend1"]?["IsUnlocked"]?.truth == false)
        draft.apply([(.thing(i), .number(0))], "")
        #expect(draft.now[.extras, "Defend1"]?["EquippedTool"]?.string == "")
    }

    @Test func theLastMarkerTakesTheMarkersAway() {
        var draft = draft(0)
        for (key, value, any) in [("flag:hasMarker_a", 1, true), ("flag:hasMarker_b", 1, true), ("flag:hasMarker_a", 0, true), ("flag:hasMarker_b", 0, false)] {
            draft.set(key, value)
            #expect(draft.now["hasMarker"]?.truth == any)
        }
    }

    @Test func theActIsFourFlags() {
        var draft = draft(0)
        for value in [2, 1, 0] {
            draft.set("act:act", value)
            #expect(draft.written["act2Started"]?.truth == (value >= 1))
            #expect(draft.written["blackThreadWorld"]?.truth == (value == 2))
            #expect(draft.written["act3_wokeUp"]?.truth == (value == 2))
        }
    }

    /// 107, because Sea of Sorrow adds a crest and tools on top of the first hundred.
    @Test func everythingIsMoreThanAHundredPercent() {
        var draft = draft(0)
        draft.apply(draft.missing(in: book.things.indices), "everything")
        #expect(draft.missing(in: book.things.indices).isEmpty)
        #expect(draft.sheet.completion == 107)
        #expect(draft.written["completionPercentage"]?.int == 107)
    }

    @Test func aFieldTakesOnlyWhatFits() {
        let draft = draft()
        #expect(book.fitting("12", for: "madeUpValue0", in: draft.now) == "12")
        #expect(book.fitting("twelve", for: "madeUpValue0", in: draft.now) == nil)
        #expect(book.fitting("99999999999", for: "madeUpValue0", in: draft.now) == nil)
        #expect(book.fitting("on", for: "madeUpValue1", in: draft.now) == "true")
        #expect(book.fitting("5", for: "madeUpValue2", in: draft.now) == "5.0")
        #expect(book.fitting("a \"b\"", for: "version", in: draft.now) == "a \\\"b\\\"")
        var quoted = draft
        quoted.apply([(.field("version"), .text(book.fitting("a \"b\" \\", for: "version", in: draft.now)!))], "x")
        #expect(quoted.written["version"] == .text("a \"b\" \\"))
        #expect(!book.fields(in: draft.now).contains("completionPercentage"), "it is worked out, so nobody can set it")
        #expect(book.fitting("1", for: "scenesVisited", in: draft.now) == nil)
        #expect(book.fitting("1", for: "noSuchField", in: draft.now) == nil)
    }
}

@Suite struct Changes {
    @Test func undoAndRedoGoThroughEveryStep() {
        var draft = draft(), seen = [draft.sheet], dice = Dice(5)
        for step in 0..<40 {
            let i = Int.random(in: book.things.indices, using: &dice), range = book.things[i].range
            draft.apply([(.thing(i), .number(Int.random(in: range.lowerBound...min(range.upperBound, range.lowerBound + 50), using: &dice)))], "\(step)")
            if draft.sheet != seen.last { seen.append(draft.sheet) }
        }
        for old in seen.dropLast().reversed() { draft.undo(); #expect(draft.sheet.differences(from: old) == []) }
        #expect(draft.undo() == nil)
        #expect(draft.text == draft.base.text)
        for new in seen.dropFirst() { draft.redo(); #expect(draft.sheet.differences(from: new) == []) }
        #expect(draft.redo() == nil)
    }

    @Test func redoGoesOnWhereDropAllStarted() {
        var draft = draft()
        for number in [5, 7, 9] { draft.apply([(.thing(thing("count:geo")), .number(number))], "\(number)") }
        draft.undo()
        draft.dropAll()
        #expect([draft.redo(), draft.redo(), draft.redo(), draft.redo()] == ["5", "7", "9", nil])
    }

    @Test func laterEditsInOneStepWin() {
        var draft = draft()
        let geo = thing("count:geo"), old = draft.sheet[geo]
        draft.apply([(.thing(geo), .number(old + 1)), (.thing(geo), .number(old))], "x")
        #expect(draft.sheet[geo] == old)
        draft.apply([(.thing(geo), .number(old + 1)), (.thing(geo), .number(old)), (.thing(geo), .number(old + 2))], "x")
        #expect(draft.sheet[geo] == old + 2)
    }

    @Test func changesMoveOntoANewerSave() {
        var draft = draft(0.4, seed: 3)
        draft.set("count:geo", 50000)
        draft.set("tool:Straight Pin", 1 - draft.number("tool:Straight Pin"))
        let pin = draft.number("tool:Straight Pin")
        let newer = try! Save(text: MadeUp.save(book, progress: 0.6, seed: 9, scenes: 6), wrapped: true)
        draft.move(onto: newer)
        #expect(draft.number("count:geo") == 50000)
        #expect(draft.number("tool:Straight Pin") == pin)
        #expect(draft.number("level:maxHealthBase") == Sheet(newer.player, book)[thing("level:maxHealthBase")])
        draft.dropAll()
        #expect(draft.text == newer.text)
    }

    @Test func aChangeTheOtherWayRoundIsNoChange() {
        var draft = draft()
        let old = draft.number("count:geo")
        draft.set("count:geo", 7)
        draft.set("count:geo", old)
        #expect(draft.changes.isEmpty)
        #expect(draft.text == draft.base.text)
    }
}

@Suite struct Finding {
    @Test func namesComeBeforeTexts() {
        #expect(book.find("rosaries").first == thing("count:geo"))
        #expect(book.find("swift").first == thing("flag:hasDash"))
        #expect(book.find("drifter's").first == thing("flag:hasBrolly"))
        #expect(book.find("").isEmpty)
        #expect(book.find("no such thing at all").isEmpty)
    }

    @Test func aNumberAfterANameSetsIt() {
        #expect(book.command("rosaries 50,000")! == (thing("count:geo"), 50000))
        #expect(book.command("Rosaries 1.5k")! == (thing("count:geo"), 1500))
        #expect(book.command("masks 99")! == (thing("level:maxHealthBase"), 10))
        #expect(book.command("rosaries -5") == nil)
        #expect(book.command("rosaries 8.9") == nil)
        #expect(book.command("rosaries 8.9k")! == (thing("count:geo"), 8900))
        #expect(book.command("rosaries") == nil)
        #expect(book.nearest("rosarys", ["Rosaries", "Masks"]) == "Rosaries")
        #expect(book.nearest("xyz", ["Rosaries", "Masks"]) == nil)
    }
}

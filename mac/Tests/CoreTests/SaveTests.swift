import Core
import Files
import MadeUp
import Testing

let book = readBook("Resources/things")!

let shapes = [0, 0.05, 0.3, 0.5, 0.75, 0.95, 1].enumerated().map {
    MadeUp.save(book, progress: $0.element, seed: UInt64($0.offset + 1), scenes: 20)
}

@Suite struct ReadingAndWriting {
    @Test func aSaveComesBackByteForByte() throws {
        for text in shapes + [MadeUp.save(book, progress: 0.6)] {
            for wrapped in [true, false] {
                let file = Container.close(text, wrapped: wrapped, aes)
                let save = try Save(file: file, aes)
                #expect(save.wrapped == wrapped)
                #expect(Container.close(Draft(save, book).text, wrapped: save.wrapped, aes) == file)
                #expect(save.text(with: save.player) == text)
            }
        }
    }

    @Test func everyLengthOfTextComesBack() throws {
        for count in 0...70 {
            let text = Array("{\"playerData\":{\"silkMax\":9,\"x\":\"\(String(repeating: "é", count: count))\"}}".utf8)
            let file = Container.close(text, wrapped: true, aes)
            #expect(try Save(file: file, aes).text == text)
        }
    }

    @Test func numbersKeepTheTextTheyHad() throws {
        let text = #"{ "playerData" : { "silkMax" : 9, "a":-0.0, "b":1.401298E-45, "c":100000000000000000000, "d":1.0, "geo":5, "e":"q\"\\\u00e9\/" , "f":[ ], "g":{ }, "h":null } , "sceneData" : [ 1 , 2 ] }"#
        let save = try Save(text: Array(text.utf8), wrapped: false)
        #expect(Draft(save, book).text == Array(text.utf8))
        var draft = Draft(save, book)
        draft.apply([(.field("a"), .text("2")), (.thing(book["count:geo"]!), .number(7))], "")
        #expect(String(decoding: draft.text, as: UTF8.self) == #"{ "playerData" : {"silkMax":9,"a":2.0,"b":1.401298E-45,"c":100000000000000000000,"d":1.0,"geo":7,"e":"q\"\\\u00e9\/","f":[],"g":{},"h":null} , "sceneData" : [ 1 , 2 ] }"#)
    }

    @Test func aDamagedFileIsRefused() {
        let file = Container.close(shapes[3], wrapped: true, aes)
        func why(_ bytes: [UInt8]) -> Unreadable? {
            do { _ = try Save(file: bytes, aes); return nil } catch { return error }
        }
        #expect(why([]) == .empty)
        #expect(why(Array("  \n".utf8)) == .empty)
        #expect(why([0xFF, 0xD8, 0xFF, 0xE0]) == .notASave)
        #expect(why(Array("{}".utf8)) == .notASave)
        #expect(why(Array("{\"playerData\":{\"geo\":5}}".utf8)) == .firstGame)
        #expect(why(Array("{\"playerData\":5}".utf8)) == .notASave)
        for end in stride(from: 1, to: file.count, by: 997) { #expect(why(Array(file[..<end])) == .cutShort) }
        #expect(why(file + [0]) == .damaged)
        for at in stride(from: 26, to: file.count, by: 1709) {
            var other = file
            other[at] = 0x21
            #expect(why(other) == .damaged, "byte \(at)")
        }
    }

    /// A changed byte inside must never crash. If the file still opens, writing it back must change nothing.
    @Test func anyChangedByteIsRefusedOrKept() {
        let text = shapes[2]
        var dice = Dice(7)
        for _ in 0..<150 {
            var other = text
            for _ in 0..<Int.random(in: 1...3, using: &dice) {
                other[Int.random(in: 0..<other.count, using: &dice)] = UInt8.random(in: 0...255, using: &dice)
            }
            if let save = try? Save(text: other, wrapped: true) { #expect(Draft(save, book).text == other) }
        }
    }

    @Test func wrongJsonIsRefused() {
        for text in [#"{"playerData":{"silkMax":9}"#, #"{"playerData":{"silkMax":9}}}"#, #"{"playerData":{"silkMax":9,}}"#, #"{"playerData":{"silkMax":09x}}"#,
                     #"{"playerData":{"silkMax":9,"a":tru}}"#, #"{"playerData":{"silkMax":9,"a":"\x"}}"#, #"{"playerData":{"silkMax":9 "a":1}}"#,
                     #"{"playerData":{"silkMax":9}} x"#, #"{"playerData":{"silkMax":9},"sceneData":[1,}"#, "{\"playerData\":{\"silkMax\":9,\"a\":\"\n\"}}",
                     #"{"playerData":{"silkMax":9},"deep":\#(String(repeating: "[", count: 5000))"#] {
            #expect(throws: Unreadable.self, "\(text.prefix(60))") { try Save(text: Array(text.utf8), wrapped: true) }
        }
    }
}

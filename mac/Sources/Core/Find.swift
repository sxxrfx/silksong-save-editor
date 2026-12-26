extension Book {
    public func find(_ query: String) -> [Int] {
        let query = plain(query)
        guard !query.isEmpty else { return [] }
        let words = query.split(separator: " ")
        var ranked: [[Int]] = [[], [], [], []]
        for (i, thing) in things.enumerated() {
            let name = plain(thing.name)
            if name == query { ranked[0].append(i); continue }
            if name.hasPrefix(query) { ranked[1].append(i); continue }
            if words.allSatisfy({ has(name, $0) }) { ranked[2].append(i); continue }
            let all = name + " " + plain(thing.group) + " " + plain(thing.about)
            if words.allSatisfy({ has(all, $0) }) { ranked[3].append(i) }
        }
        return ranked.flatMap { $0 }
    }

    public func command(_ query: String) -> (thing: Int, number: Int)? {
        let query = plain(query)
        guard let space = query.lastIndex(of: " ") else { return nil }
        guard let number = Book.number(String(query[query.index(after: space)...])),
              let thing = find(String(query[..<space])).first(where: { !things[$0].isSwitch && things[$0].choices == nil })
        else { return nil }
        let range = things[thing].range
        return (thing, min(max(number, range.lowerBound), range.upperBound))
    }

    /// 50000, 50,000 and 50k are the same.
    public static func number(_ typed: String) -> Int? {
        var amount = typed.lowercased().filter { $0 != "," && $0 != " " }, times = 1.0
        if amount.last == "k" { amount.removeLast(); times = 1000 }
        guard let number = Double(amount).map({ $0 * times }), number >= 0, number < 1e10, abs(number - number.rounded()) < 1e-6, amount.first != "+" else { return nil }
        return Int(number.rounded())
    }

    public func nearest(_ word: String, _ names: [String]) -> String? {
        let word = Array(plain(word).utf8)
        let best = names.map { ($0, steps(word, Array(plain($0).utf8))) }.min { $0.1 < $1.1 }
        return best.flatMap { $0.1 <= max(2, word.count / 3) ? $0.0 : nil }
    }

    private func steps(_ a: [UInt8], _ b: [UInt8]) -> Int {
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var corner = row[0]
            row[0] = i + 1
            for (j, y) in b.enumerated() {
                let up = row[j + 1]
                row[j + 1] = min(up + 1, row[j] + 1, corner + (x == y ? 0 : 1))
                corner = up
            }
        }
        return row[b.count]
    }
}

func plain(_ text: String) -> String {
    String(text.lowercased().map { $0 == "’" ? "'" : $0 })
}

private func has(_ text: String, _ word: Substring) -> Bool {
    let text = Array(text.utf8), word = Array(word.utf8)
    guard text.count >= word.count else { return false }
    return (0...(text.count - word.count)).contains { text[$0..<($0 + word.count)].elementsEqual(word) }
}

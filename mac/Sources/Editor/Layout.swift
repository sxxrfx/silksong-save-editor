import Core

/// The whole save fits in the window, so a larger window makes larger tiles. With larger pictures it only fits across.
public struct Layout: Equatable {
    public struct Section: Equatable { public let x: Double, y: Double, width: Double, height: Double }

    private static let columns = [["hornet", "tools", "crests"], ["items", "wishes"], ["journal", "travel", "bosses"]]
    static let header = 28.0, gap = 22.0, below = 6.0

    public private(set) var pitch = 12.0
    public private(set) var tiles: [(x: Double, y: Double)] = []
    public private(set) var sections: [Section] = []
    public private(set) var height = 0.0

    public static func == (a: Layout, b: Layout) -> Bool { a.pitch == b.pitch && a.sections == b.sections }

    public init(_ book: Book, width: Double, height: Double, larger: Bool = false) {
        func fit(_ pitch: Double, _ height: Double) -> [Int]? {
            let wide = Layout.columns.map { Layout.narrowest(book, $0, rows: { (height - Double($0) * (Layout.header + Layout.below)) / pitch }) }
            return Double(wide.reduce(0, +)) * pitch <= width - Layout.gap * 2 ? wide : nil
        }
        var wide: [Int]?, half = 160.0
        while wide == nil, half > 20 {
            half -= 1
            pitch = half / 2
            wide = fit(pitch, height)
        }
        if larger {
            pitch = (pitch * 1.5).rounded()
            wide = stride(from: height, to: height * 8, by: pitch).lazy.compactMap { [pitch] in fit(pitch, $0) }.first
        }
        let columns = wide ?? Layout.columns.map { _ in 12 }
        tiles = Array(repeating: (0, 0), count: book.things.count)
        sections = Array(repeating: Section(x: 0, y: 0, width: 0, height: 0), count: book.sections.count)
        let spare = max(0, width - Double(columns.reduce(0, +)) * pitch - Layout.gap * 2) / 2
        var x = 0.0
        for (column, across) in zip(Layout.columns, columns) {
            var y = 0.0
            for id in column {
                let section = book.sections.firstIndex { $0.id == id }!, top = y + Layout.header
                let rows = Layout.flow(book, book.sections[section], across) { [pitch] thing, column, row in
                    tiles[thing] = (x + Double(column) * pitch, top + Double(row) * pitch)
                }
                let height = Layout.header + Double(rows) * pitch
                sections[section] = Section(x: x, y: y, width: Double(across) * pitch, height: height)
                y += height + Layout.below
            }
            self.height = max(self.height, y)
            x += Double(across) * pitch + Layout.gap + spare
        }
        self.width = x - Layout.gap - spare
    }

    public private(set) var width = 0.0

    @discardableResult
    private static func flow(_ book: Book, _ section: Book.Section, _ across: Int, _ put: (Int, Int, Int) -> Void = { _, _, _ in }) -> Int {
        var at = 0
        for group in section.groups {
            if at % across != 0 { at += 1 }
            for thing in group.things {
                put(thing, at % across, at / across)
                at += 1
            }
        }
        return (at + across - 1) / across
    }

    private static func narrowest(_ book: Book, _ column: [String], rows: (Int) -> Double) -> Int {
        let sections = book.sections.filter { column.contains($0.id) }, most = Int(rows(sections.count))
        return (3...80).first { across in sections.reduce(0) { $0 + flow(book, $1, across) } <= most } ?? 99
    }

    public func next(from tile: Int, _ dx: Double, _ dy: Double) -> Int? {
        let here = tiles[tile]
        var best: Int?, least = Double.infinity
        for (i, there) in tiles.enumerated() where i != tile {
            let along = (there.x - here.x) * dx + (there.y - here.y) * dy
            let aside = abs((there.x - here.x) * dy) + abs((there.y - here.y) * dx)
            if along > 4, along + aside * 3 < least { (best, least) = (i, along + aside * 3) }
        }
        return best
    }
}

import AppKit

struct Theme {
    /// `main` is the one accent. It means yours: what you changed, and what you can do. `past` is the only other signal.
    let back, panel, selected, tile, line, edge, text, second, third, main, onMain, past: NSColor
    let types: [NSColor]
    let missing: Float
    let isDark: Bool

    static let dark = Theme(back: 0x07080B, panel: 0x13161F, selected: 0x23262F, tile: 0x171B26, line: 0x23262F, edge: 0x3A3E4A,
                            text: 0xF5F6F8, second: 0xB9B6B0, third: 0x96938E, main: 0xD5C4FF, onMain: 0x1C1036, past: 0x7DE3FF,
                            types: [0xFF8F7D, 0x86B6FF, 0xF0D060, 0xF5F6F8], missing: 0.3, isDark: true)
    static let light = Theme(back: 0xF4F2EC, panel: 0xFFFFFF, selected: 0xE2DFD5, tile: 0x13161F, line: 0xD6D2C6, edge: 0xA39F93,
                             text: 0x0B0D12, second: 0x4D4F55, third: 0x66686E, main: 0x3B1A9E, onMain: 0xFFFFFF, past: 0x153CC6,
                             types: [0xB81D0C, 0x153CC6, 0x8A6A00, 0x0B0D12], missing: 0.3, isDark: false)

    private init(back: Int, panel: Int, selected: Int, tile: Int, line: Int, edge: Int, text: Int, second: Int, third: Int,
                 main: Int, onMain: Int, past: Int, types: [Int], missing: Float, isDark: Bool) {
        (self.back, self.panel, self.selected, self.tile, self.line, self.edge) = (hex(back), hex(panel), hex(selected), hex(tile), hex(line), hex(edge))
        (self.text, self.second, self.third, self.main, self.onMain, self.past) = (hex(text), hex(second), hex(third), hex(main), hex(onMain), hex(past))
        self.types = types.map(hex)
        self.missing = missing
        self.isDark = isDark
    }
}

func hex(_ rgb: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
}

var theme = Theme.dark

struct Type {
    var size: CGFloat = 13
    var weight = NSFont.Weight.regular
    var align = NSTextAlignment.left
    var lines = 1
    /// Space between letters, as a part of the size.
    var spacing: CGFloat = 0

    static let plain = Type(), strong = Type(weight: .semibold), centre = Type(align: .center)
    static let number = Type(weight: .bold, spacing: -0.05), sentence = Type(weight: .semibold, lines: 0, spacing: -0.026)

    var font: NSFont { .monospacedDigitSystemFont(ofSize: size, weight: weight) }

    func attributes(_ color: NSColor) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = lines == 1 ? .byTruncatingTail : .byWordWrapping
        if size > 21 { style.lineHeightMultiple = 0.88 }
        return [.font: font, .foregroundColor: color, .paragraphStyle: style, .kern: size * spacing]
    }

    func measure(_ text: String, width: CGFloat = .greatestFiniteMagnitude) -> NSSize {
        let size = NSAttributedString(string: text, attributes: attributes(.black))
            .boundingRect(with: NSSize(width: width, height: 2000), options: [.usesLineFragmentOrigin]).size
        return NSSize(width: ceil(size.width), height: ceil(size.height))
    }

    func draw(_ text: String, in box: NSRect, _ color: NSColor) {
        var box = box
        if lines == 1 {
            let height = measure(text).height
            box = NSRect(x: box.minX, y: (box.midY - height / 2).rounded(), width: box.width, height: height)
        }
        (text as NSString).draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attributes(color))
    }
}

func fill(_ box: NSRect, _ radius: CGFloat, _ color: NSColor) {
    color.setFill()
    NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius).fill()
}

func outline(_ box: NSRect, _ radius: CGFloat, _ color: NSColor, _ width: CGFloat = 1, dash: [CGFloat] = []) {
    let path = NSBezierPath(roundedRect: box.insetBy(dx: width / 2, dy: width / 2), xRadius: radius - width / 2, yRadius: radius - width / 2)
    path.lineWidth = width
    if !dash.isEmpty { path.setLineDash(dash, count: dash.count, phase: 0) }
    color.setStroke()
    path.stroke()
}

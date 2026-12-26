/// JSON that keeps every number and string exactly as the file had it.
public indirect enum Json: Equatable, Sendable {
    case atom(String)
    case list([Json])
    case object([Field])

    public struct Field: Equatable, Sendable {
        public var name: String
        public var value: Json

        public init(_ name: String, _ value: Json) {
            self.name = name
            self.value = value
        }
    }

    public static func bool(_ value: Bool) -> Json { .atom(value ? "true" : "false") }
    public static func int(_ value: Int) -> Json { .atom(String(value)) }

    public static func text(_ value: String) -> Json {
        var quoted = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": quoted += "\\\""
            case "\\": quoted += "\\\\"
            case _ where scalar.value < 0x20:
                let hex = String(scalar.value, radix: 16)
                quoted += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            default: quoted.unicodeScalars.append(scalar)
            }
        }
        return .atom(quoted + "\"")
    }

    public var truth: Bool { self == .atom("true") }

    public var number: Double? {
        guard case .atom(let raw) = self else { return nil }
        return Double(raw)
    }

    public var int: Int { number.map { Int(max(-9e15, min(9e15, $0))) } ?? 0 }

    /// Escapes stay as they are in the file.
    public var string: String? {
        guard case .atom(let raw) = self, raw.utf8.first == UInt8(ascii: "\"") else { return nil }
        return String(raw.dropFirst().dropLast())
    }

    static func fitsInQuotes(_ text: String) -> Bool {
        Array("\"\(text)\"".utf8).withUnsafeBufferPointer { bytes in
            var reader = JsonReader(bytes)
            return (try? reader.string()) != nil && reader.at == bytes.count
        }
    }

    /// Silksong tells 5 from 5.0, so a number is written the way the old one was.
    func replaced(by value: Int) -> Json {
        guard case .atom(let raw) = self, raw.contains(".") else { return .int(value) }
        return .atom("\(value).0")
    }

    // Taking the array out before changing it keeps Swift from copying it.
    public var fields: [Field] {
        get {
            guard case .object(let fields) = self else { return [] }
            return fields
        }
        _modify {
            var fields = self.fields
            self = .atom("")
            defer { self = .object(fields) }
            yield &fields
        }
    }

    public var items: [Json] {
        get {
            guard case .list(let items) = self else { return [] }
            return items
        }
        _modify {
            var items = self.items
            self = .atom("")
            defer { self = .list(items) }
            yield &items
        }
    }

    public subscript(name: String) -> Json? {
        get {
            guard case .object(let fields) = self else { return nil }
            return fields.first { $0.name == name }?.value
        }
        set {
            guard let newValue else { return }
            if let at = fields.firstIndex(where: { $0.name == name }) {
                fields[at].value = newValue
            } else {
                fields.append(Field(name, newValue))
            }
        }
    }

    public var written: String {
        var out: [UInt8] = []
        write(to: &out)
        return String(decoding: out, as: UTF8.self)
    }

    public func write(to out: inout [UInt8]) {
        switch self {
        case .atom(let raw): out.append(contentsOf: raw.utf8)
        case .list(let items):
            out.append(UInt8(ascii: "["))
            for (i, item) in items.enumerated() {
                if i > 0 { out.append(UInt8(ascii: ",")) }
                item.write(to: &out)
            }
            out.append(UInt8(ascii: "]"))
        case .object(let fields):
            out.append(UInt8(ascii: "{"))
            for (i, field) in fields.enumerated() {
                if i > 0 { out.append(UInt8(ascii: ",")) }
                out.append(UInt8(ascii: "\""))
                out.append(contentsOf: field.name.utf8)
                out.append(UInt8(ascii: "\""))
                out.append(UInt8(ascii: ":"))
                field.value.write(to: &out)
            }
            out.append(UInt8(ascii: "}"))
        }
    }
}

struct JsonReader {
    struct Wrong: Error {}

    let bytes: UnsafeBufferPointer<UInt8>
    var at = 0
    var depth = 0

    init(_ bytes: UnsafeBufferPointer<UInt8>) { self.bytes = bytes }

    var next: UInt8 { at < bytes.count ? bytes[at] : 0 }

    mutating func space() {
        while at < bytes.count, [0x20, 0x0A, 0x0D, 0x09].contains(bytes[at]) { at += 1 }
    }

    mutating func take(_ byte: Unicode.Scalar) throws {
        space()
        guard next == UInt8(ascii: byte) else { throw Wrong() }
        at += 1
    }

    mutating func each(_ open: Unicode.Scalar, _ close: Unicode.Scalar,
                       _ each: (inout JsonReader) throws -> Void) throws {
        try take(open)
        depth += 1
        guard depth < 64 else { throw Wrong() }
        space()
        if next == UInt8(ascii: close) {
            at += 1
        } else {
            while true {
                try each(&self)
                space()
                if next == UInt8(ascii: close) { at += 1; break }
                try take(",")
            }
        }
        depth -= 1
    }

    mutating func name() throws -> Range<Int> {
        space()
        let name = try string()
        try take(":")
        space()
        return name
    }

    mutating func string() throws -> Range<Int> {
        guard next == UInt8(ascii: "\"") else { throw Wrong() }
        at += 1
        let start = at
        while at < bytes.count {
            switch bytes[at] {
            case UInt8(ascii: "\""):
                at += 1
                return start..<(at - 1)
            case UInt8(ascii: "\\"):
                at += 1
                switch next {
                case UInt8(ascii: "u"):
                    let hex = (at + 1)..<(at + 5)
                    guard hex.upperBound <= bytes.count, hex.allSatisfy({ isHex(bytes[$0]) }) else { throw Wrong() }
                    at += 5
                case let byte where Array("\"\\/bfnrt".utf8).contains(byte): at += 1
                default: throw Wrong()
                }
            case 0..<0x20: throw Wrong()
            default: at += 1
            }
        }
        throw Wrong()
    }

    private func isHex(_ byte: UInt8) -> Bool {
        (0x30...0x39).contains(byte) || (0x41...0x46).contains(byte) || (0x61...0x66).contains(byte)
    }

    mutating func word() throws {
        let start = at
        while at < bytes.count, !Array(",]} \n\r\t:[{\"".utf8).contains(bytes[at]) { at += 1 }
        let word = text(start..<at)
        guard ["true", "false", "null"].contains(word) || isNumber(word) else { throw Wrong() }
    }

    private func isNumber(_ word: String) -> Bool {
        guard let last = word.utf8.last, (0x30...0x39).contains(last), let first = word.utf8.first,
              first == UInt8(ascii: "-") || (0x30...0x39).contains(first) else { return false }
        return word.utf8.allSatisfy { (0x30...0x39).contains($0) || Array("+-.eE".utf8).contains($0) } && Double(word) != nil
    }

    func text(_ range: Range<Int>) -> String {
        String(decoding: UnsafeBufferPointer(rebasing: bytes[range]), as: UTF8.self)
    }

    mutating func value() throws -> Json {
        space()
        let start = at
        switch next {
        case UInt8(ascii: "{"):
            var fields: [Json.Field] = []
            try each("{", "}") { reader in
                let name = try reader.name()
                fields.append(Json.Field(reader.text(name), try reader.value()))
            }
            return .object(fields)
        case UInt8(ascii: "["):
            var items: [Json] = []
            try each("[", "]") { items.append(try $0.value()) }
            return .list(items)
        case UInt8(ascii: "\""): _ = try string()
        default: try word()
        }
        return .atom(text(start..<at))
    }

    mutating func skip() throws {
        space()
        switch next {
        case UInt8(ascii: "{"): try each("{", "}") { _ = try $0.name(); try $0.skip() }
        case UInt8(ascii: "["): try each("[", "]") { try $0.skip() }
        case UInt8(ascii: "\""): _ = try string()
        default: try word()
        }
    }
}

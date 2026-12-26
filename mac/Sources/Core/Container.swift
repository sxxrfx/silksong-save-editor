/// The Mac keeps a save as a small .NET header, a length, Base64, and one byte at the end. Under the Base64 is AES
/// with the key that every copy of the game has. A save from a Switch is the plain JSON.
public enum Container {
    /// AES-256 in ECB mode on whole blocks. The platform brings it, so that nothing here needs a Mac.
    public typealias Cipher = (_ blocks: [UInt8], _ encrypt: Bool) -> [UInt8]

    public static let key = Array("UKu52ePUBwetZ9wNX88o54dnfKRu0T1l".utf8)
    static let head: [UInt8] = [0, 1, 0, 0, 0, 255, 255, 255, 255, 1, 0, 0, 0, 0, 0, 0, 0, 6, 1, 0, 0, 0]
    static let tail: UInt8 = 11

    public static func open(_ file: [UInt8], _ cipher: Cipher) throws(Unreadable) -> (text: [UInt8], wrapped: Bool) {
        guard let first = file.first(where: { ![0x20, 0x0A, 0x0D, 0x09].contains($0) }) else { throw .empty }
        if first == UInt8(ascii: "{") { return (file, false) }
        guard file.count > head.count, file.starts(with: head) else {
            throw head.starts(with: file) ? .cutShort : .notASave
        }
        var at = head.count, length = 0, shift = 0
        while true {
            guard at < file.count, shift < 35 else { throw .cutShort }
            length |= Int(file[at] & 127) << shift
            shift += 7
            at += 1
            if file[at - 1] < 128 { break }
        }
        guard at + length < file.count else { throw .cutShort }
        guard at + length + 1 == file.count, file[at + length] == tail,
              let blocks = Base64.decode(file[at..<(at + length)]), !blocks.isEmpty, blocks.count % 16 == 0
        else { throw .damaged }
        var text = cipher(blocks, false)
        guard text.count == blocks.count, let pad = text.last, (1...16).contains(pad),
              text.suffix(Int(pad)).allSatisfy({ $0 == pad }) else { throw .damaged }
        text.removeLast(Int(pad))
        return (text, true)
    }

    public static func close(_ text: [UInt8], wrapped: Bool, _ cipher: Cipher) -> [UInt8] {
        guard wrapped else { return text }
        let pad = 16 - text.count % 16
        let body = Base64.encode(cipher(text + [UInt8](repeating: UInt8(pad), count: pad), true))
        var file = head
        file.reserveCapacity(body.count + 32)
        var length = body.count
        while length >= 128 {
            file.append(UInt8(length & 127) | 128)
            length >>= 7
        }
        file.append(UInt8(length))
        file += body
        file.append(tail)
        return file
    }
}

public enum Unreadable: Error, Equatable, Sendable {
    case empty, notASave, cutShort, damaged, firstGame

    public var words: String {
        switch self {
        case .empty: "it is empty"
        case .notASave: "it isn’t a Silksong save"
        case .cutShort: "it stops halfway through"
        case .damaged: "it is damaged"
        case .firstGame: "it is from the first Hollow Knight"
        }
    }
}

enum Base64 {
    private static let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".utf8)
    private static let values: [UInt8] = {
        var values = [UInt8](repeating: 255, count: 256)
        for (i, letter) in letters.enumerated() { values[Int(letter)] = UInt8(i) }
        return values
    }()

    static func encode(_ bytes: [UInt8]) -> [UInt8] {
        [UInt8](unsafeUninitializedCapacity: (bytes.count + 2) / 3 * 4) { out, count in
            letters.withUnsafeBufferPointer { letters in
                var i = 0
                while i < bytes.count {
                    let left = bytes.count - i
                    let three = Int(bytes[i]) << 16 | (left > 1 ? Int(bytes[i + 1]) << 8 : 0) | (left > 2 ? Int(bytes[i + 2]) : 0)
                    out[count] = letters[three >> 18]
                    out[count + 1] = letters[three >> 12 & 63]
                    out[count + 2] = left > 1 ? letters[three >> 6 & 63] : UInt8(ascii: "=")
                    out[count + 3] = left > 2 ? letters[three & 63] : UInt8(ascii: "=")
                    count += 4
                    i += 3
                }
            }
        }
    }

    /// Only the one way of writing it that `encode` uses, so that nothing changes on the way back.
    static func decode(_ text: ArraySlice<UInt8>) -> [UInt8]? {
        guard text.count % 4 == 0, !text.isEmpty else { return text.isEmpty ? [] : nil }
        let pad = text.suffix(2).reduce(0) { $0 + ($1 == UInt8(ascii: "=") ? 1 : 0) }
        var good = true
        let bytes = [UInt8](unsafeUninitializedCapacity: text.count / 4 * 3) { out, count in
            text.withUnsafeBufferPointer { text in
                values.withUnsafeBufferPointer { values in
                    let whole = text.count - pad
                    var i = 0, wrong: UInt8 = 0
                    while i < text.count {
                        var four = 0
                        for j in i..<(i + 4) {
                            let value = j < whole ? values[Int(text[j])] : 0
                            wrong |= value
                            four = four << 6 | Int(value & 63)
                        }
                        out[count] = UInt8(four >> 16)
                        out[count + 1] = UInt8(four >> 8 & 255)
                        out[count + 2] = UInt8(four & 255)
                        if i + 4 == text.count, four & ((1 << (8 * pad)) - 1) != 0 { wrong |= 64 }
                        count += 3
                        i += 4
                    }
                    good = wrong < 64
                }
            }
            count -= pad
        }
        return good ? bytes : nil
    }
}

public func restorePoint(_ text: [UInt8]) -> [UInt8]? {
    let found = try? text.withUnsafeBufferPointer { bytes -> Range<Int>? in
        var reader = JsonReader(bytes), place: Range<Int>?
        try reader.each("{", "}") { reader in
            let name = try reader.name()
            if reader.text(name) == "data" { place = try reader.string() } else { try reader.skip() }
        }
        return place
    }
    guard let place = found ?? nil else { return nil }
    return Base64.decode(text[place])
}

import Files

public struct Settings: Equatable {
    public enum Keep: String, CaseIterable { case all = "All of them", hundred = "The last 100", month = "The last 30 days" }
    public enum Look: String, CaseIterable { case mac = "Like the Mac", light = "Light", dark = "Dark" }

    public var folder: String?
    public var slot: Int?
    public var keep = Keep.all
    public var bringIn = true
    public var asks = true
    public var over = true
    public var look = Look.mac
    public var larger = false
    public var frame: String?

    public init() {}

    public init(_ path: String) {
        guard let file = try? readFile(path) else { return }
        for line in String(decoding: file, as: UTF8.self).split(separator: "\n") {
            let words = line.split(separator: " ", maxSplits: 1)
            guard words.count == 2 else { continue }
            let value = String(words[1])
            switch words[0] {
            case "folder": folder = value
            case "window": frame = value
            case "slot": slot = Int(value).flatMap { (1...4).contains($0) ? $0 : nil }
            case "keep": keep = Keep(rawValue: value) ?? .all
            case "look": look = Look(rawValue: value) ?? .mac
            case "bring-in": bringIn = value == "yes"
            case "asks": asks = value == "yes"
            case "over": over = value == "yes"
            case "larger": larger = value == "yes"
            default: break
            }
        }
    }

    public func write(_ path: String) {
        var lines = ["keep \(keep.rawValue)", "look \(look.rawValue)"]
        if let folder { lines.append("folder \(folder)") }
        if let frame { lines.append("window \(frame)") }
        if let slot { lines.append("slot \(slot)") }
        for (name, on) in [("bring-in", bringIn), ("asks", asks), ("over", over), ("larger", larger)] { lines.append("\(name) \(on ? "yes" : "no")") }
        try? replaceFile(path, Array((lines.joined(separator: "\n") + "\n").utf8))
    }
}

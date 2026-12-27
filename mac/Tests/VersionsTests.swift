import Core
import Darwin
import Files

private func base64(_ bytes: [UInt8]) -> String {
    let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")
    return stride(from: 0, to: bytes.count, by: 3).map { i in
        let left = min(3, bytes.count - i), three = (0..<3).reduce(0) { $0 << 8 | (i + $1 < bytes.count ? Int(bytes[i + $1]) : 0) }
        return String((0...3).map { $0 > left ? "=" : letters[three >> (18 - 6 * $0) & 63] })
    }.joined()
}

func versionTests() {
    // The window keeps versions from two threads.
    test("versions: four threads keep theirs at the same time") {
        let versions = Versions(Folder().path), failed = UnsafeMutableBufferPointer<Int>.allocate(capacity: 4)
        failed.initialize(repeating: 0)
        let threads = (0..<4).map { i in
            thread { for number in 0..<30 where (try? versions.keep(World.save("\(i)", number, 20_000), .edited, time: now())) == nil { failed[i] += 1 } }
        }
        threads.forEach { $0() }
        let all = versions.all()
        expect(failed.reduce(0, +) == 0 && all.count == 120, "\(all.count) kept")
        expect(all.allSatisfy { (try? versions.read($0)) != nil })
    }

    test("versions: the copies that the game keeps are brought in once, and stay where they are") {
        let folder = Folder(), path = folder.path + "/saves"
        mkdir(path, 0o755)
        mkdir(path + "/Restore_Points1", 0o755)
        let saves = try need(Saves(path, data: folder.path + "/data")), versions = saves.versions(1)
        func save(_ number: Int) -> [UInt8] { World.save("game", number) }
        func put(_ name: String, _ bytes: [UInt8], at time: Int) throws {
            try replaceFile(path + "/" + name, bytes)
            utimes(path + "/" + name, [timeval(tv_sec: time, tv_usec: 0), timeval(tv_sec: time, tv_usec: 0)])
        }
        let point = Array("{\"version\":\"1.0\",\"data\":\"\(base64(save(5)))\"}".utf8)
        try put("user1.dat", save(1), at: 5000)
        try put("user1.dat.bak71", save(2), at: 2000)
        try put("user1.dat.bak72", save(2), at: 3000)
        try put("user1_1.0.1.dat", save(3), at: 1000)
        try put("user1.dat.bak73", Array(save(4).prefix(200)), at: 4000)
        try put("user2.dat.bak1", save(6), at: 4500)
        try put("Restore_Points1/restoreData1.dat", Container.close(point, wrapped: true, aes), at: 4000)
        let before = names(in: path).sorted()
        for _ in 1...2 {
            saves.bringIn(1)
            let all = versions.all()
            expect(all.map(\.print) == [3, 2, 5].map { fingerprint(save($0)) })
            expect(all.first?.time == 1000 && all.last?.time == 4000)
            expect(all.allSatisfy { $0.kind == .gameCopy })
            expect(try versions.read(need(all.last)) == save(5))
        }
        expect(names(in: path).sorted() == before)
    }

    test("versions: old ones go, but not the ten newest, the current one or one with a name") {
        let versions = Versions(Folder().path + "/versions")
        for number in 1...30 { try versions.keep(World.save("game", number), .game, time: Double(number)) }
        let named = try versions.rename(versions.all()[2], to: "Before Act 3"), current = versions.all()[4]
        versions.trim(keeping: nil, days: nil, current: current.print)
        expect(versions.all().count == 30)
        versions.trim(keeping: 20, days: nil, current: current.print)
        expect(versions.all().map(\.time) == [3, 5] + (11...30).map(Double.init))
        versions.trim(keeping: nil, days: 30, current: current.print)
        expect(versions.all().map(\.time) == [3, 5] + (21...30).map(Double.init))
        expect(versions.all().contains(named))
    }

    test("versions: any name can be given, and comes back as it was") {
        let versions = Versions(Folder().path)
        var version = try versions.keep(World.save("game", 1), .game, time: 1)
        for name in ["Before / after 100%", "%2F", "a-b-c", "..", "Перо и шёлк 🪡", String(repeating: "ß/", count: 200), ""] {
            version = try versions.rename(version, to: name)
            let found = try need(versions.all().first)
            expect(versions.all().count == 1 && found == version && name.hasPrefix(found.name) && (found.name == name || name.count > 100), found.name)
            expect(try versions.read(found) == World.save("game", 1))
        }
    }

    test("versions: a damaged one is never passed off as whole") {
        let versions = Versions(Folder().path + "/versions"), save = World.save("game", 1)
        let version = try versions.keep(save, .game, time: 1), path = versions.folder + "/" + names(in: versions.folder)[0]
        let good = try readFile(path)
        for at in stride(from: 0, to: good.count, by: 7) {
            var bad = good
            bad[at] ^= 0x10
            bad.withUnsafeBytes { bytes in
                let file = open(path, O_WRONLY | O_TRUNC)
                defer { close(file) }
                expect(write(file, bytes.baseAddress, bytes.count) == good.count)
            }
            expect((try? versions.read(version)).map { $0 == save } ?? true, "byte \(at)")
        }
        try replaceFile(path, Array(good.prefix(good.count / 2)))
        expectThrows(Trouble.self) { _ = try versions.read(version) }
        expect(versions.all() == [version])
    }
}

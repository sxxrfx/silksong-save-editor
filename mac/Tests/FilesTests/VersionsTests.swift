import Core
import Darwin
import Files
import Foundation
import MadeUp
import Testing

@Suite struct Keeping {
    /// The window keeps versions from two threads.
    @Test func twoAtTheSameTime() throws {
        let folder = Folder(), versions = Versions(folder.path)
        let failed = UnsafeMutableBufferPointer<Int>.allocate(capacity: 4)
        failed.initialize(repeating: 0)
        defer { failed.deallocate() }
        let group = DispatchGroup()
        // Threads of its own: when other tests fill the shared pool, `concurrentPerform` does one after the other.
        for thread in 0..<4 {
            group.enter()
            Thread.detachNewThread {
                for number in 0..<60 { if (try? versions.keep(World.save("\(thread)", number, 20_000), .edited, time: now())) == nil { failed[thread] += 1 } }
                group.leave()
            }
        }
        group.wait()
        let all = versions.all()
        #expect(failed.reduce(0, +) == 0 && all.count == 240)
        #expect(all.allSatisfy { (try? versions.read($0)) != nil })
    }

    @Test func theCopiesTheGameKeepsAreBroughtInOnce() throws {
        let folder = Folder(), path = folder.path + "/saves"
        mkdir(path, 0o755)
        mkdir(path + "/Restore_Points1", 0o755)
        let saves = try #require(Saves(path, data: folder.path + "/data")), versions = saves.versions(1)
        func save(_ number: Int) -> [UInt8] { World.save("game", number) }
        func put(_ name: String, _ bytes: [UInt8], at time: Int) throws {
            try replaceFile(path + "/" + name, bytes)
            utimes(path + "/" + name, [timeval(tv_sec: time, tv_usec: 0), timeval(tv_sec: time, tv_usec: 0)])
        }
        let point = Array("{\"version\":\"1.0\",\"data\":\"\(Data(save(5)).base64EncodedString())\"}".utf8)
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
            #expect(all.map(\.print) == [3, 2, 5].map { fingerprint(save($0)) })
            #expect(all[0].time == 1000 && all[2].time == 4000)
            #expect(all.allSatisfy { $0.kind == .gameCopy })
            #expect(try versions.read(all[2]) == save(5))
        }
        #expect(names(in: path).sorted() == before)
    }

    @Test func oldVersionsGoButNotTheOnesThatMatter() throws {
        let folder = Folder(), versions = Versions(folder.path + "/versions")
        for number in 1...30 { try versions.keep(World.save("game", number), .game, time: Double(number)) }
        let named = try versions.rename(versions.all()[2], to: "Before Act 3"), current = versions.all()[4]
        versions.trim(keeping: nil, days: nil, current: current.print)
        #expect(versions.all().count == 30)
        versions.trim(keeping: 20, days: nil, current: current.print)
        #expect(versions.all().map(\.time) == [3, 5] + (11...30).map(Double.init))
        versions.trim(keeping: nil, days: 30, current: current.print)
        #expect(versions.all().map(\.time) == [3, 5] + (21...30).map(Double.init))
        #expect(versions.all().contains(named))
    }

    @Test func aDamagedVersionIsNeverPassedOffAsWhole() throws {
        let folder = Folder(), versions = Versions(folder.path + "/versions"), save = World.save("game", 1)
        let version = try versions.keep(save, .game, time: 1), path = versions.folder + "/" + names(in: versions.folder)[0]
        let good = try readFile(path)
        for at in stride(from: 0, to: good.count, by: 7) {
            var bad = good
            bad[at] ^= 0x10
            try replaceFile(path, bad)
            #expect((try? versions.read(version)).map { $0 == save } ?? true, "byte \(at)")
        }
        try replaceFile(path, Array(good.prefix(good.count / 2)))
        #expect(throws: Trouble.self) { try versions.read(version) }
        #expect(versions.all() == [version])
    }

    @Test func aLinkStaysALink() throws {
        let folder = Folder(), world = World(folder.path + "/w"), base = try world.slot.read()!, mine = World.save("editor", 1)
        let link = folder.path + "/user1.dat"
        symlink(world.slot.path, link)
        #expect(try Slot(link).put(mine, over: base, .edited, world.versions) == .saved)
        #expect(try world.slot.read() == mine)
        var info = stat()
        #expect(lstat(link, &info) == 0 && info.st_mode & S_IFMT == S_IFLNK)
    }

    @Test func aFolderThatCantBeWrittenIsLeftAlone() throws {
        let folder = Folder(), world = World(folder.path + "/w"), base = try world.slot.read()!, mine = World.save("editor", 1)
        chmod(world.folder, 0o500)
        defer { chmod(world.folder, 0o755) }
        #expect(throws: Trouble(world.slot.folder + "/.user1.dat.part", code: EACCES)) { try world.slot.put(mine, over: base, .edited, world.versions) }
        #expect(try world.slot.read() == base && world.left == 0)
        #expect(world.versions.all().last?.kind == .notUsed)
    }
}

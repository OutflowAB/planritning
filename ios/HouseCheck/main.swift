import Foundation
import RoomPlan

// Checks a home with several floors from "Klar" to the queue: what lies on the disk, what it is called, and that nothing is lost when
// something goes wrong on the way. It reads RoomPlan's own types, so it is built for Mac Catalyst: ios/checks.sh HouseCheck.

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition {
        print("FAIL (line \(line)): \(message)")
        exit(1)
    }
}

/// The phone's own settings are left alone.
nonisolated final class Settings: UserDefaults, @unchecked Sendable {
    private var kept: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { kept[key] }
    override func set(_ value: Any?, forKey key: String) { kept[key] = value }
    override func removeObject(forKey key: String) { kept[key] = nil }
    override func bool(forKey key: String) -> Bool { kept[key] as? Bool ?? false }
    override func string(forKey key: String) -> String? { kept[key] as? String }
}

@main struct Check {
    static let root = URL(filePath: CommandLine.arguments[1]), queue = root.appending(path: "Skickas"), drafts = root.appending(path: "Utkast")
    /// The app, started once more.
    static func open() async -> Sync {
        let sync = Sync(
            outbox: Outbox(folder: queue), about: AboutPhone(name: "", model: "", systemVersion: "", appVersion: ""), kept: Settings(),
            keychain: Keychain(service: "husprov"), hasOwnServer: false
        )
        sync.sendNow()
        await wait()
        return sync
    }
    static func wait() async { try? await Task.sleep(for: .milliseconds(80)) }
    static func clear() { try? FileManager.default.removeItem(at: root) }
    static func names(_ sync: Sync) -> [String] { sync.queue.compactMap { $0.label?.floor }.sorted() }
    /// What stands on the sheet, in whole millimetres as in the file.
    static func written(_ floor: HomeInHand) -> ScanPlan { try! JSONDecoder().decode(SheetPlan.self, from: floor.steps.now.jsonData()).scan }
    static func request(_ file: String) -> [String: Any] {
        let place = try! FileManager.default.contentsOfDirectory(at: queue, includingPropertiesForKeys: nil).first { $0.lastPathComponent.hasPrefix(file) }!
        return try! JSONSerialization.jsonObject(with: Data(contentsOf: place)) as! [String: Any]
    }

    // An entrance floor with three rooms in an L, two bedrooms above a part of it, and a cellar.
    static func ground(_ maker: inout RoomMaker, _ low: Double = 0) {
        maker.room("kitchen", 0, 0, 4, 3.4, floor: low)
        maker.room("livingRoom", 4, 0, 5, 6, floor: low)
        maker.room("bathroom", 0, 3.4, 2, 2.6, floor: low)
    }
    static func above(_ maker: inout RoomMaker, _ low: Double = 2.7) {
        maker.room("bedroom", 0, 0, 4, 6, floor: low)
        maker.room("bedroom", 4, 0, 5, 3.5, floor: low)
    }
    static func made(turned: Double = 0, _ parts: (inout RoomMaker) -> Void...) throws -> CapturedRoom {
        var maker = RoomMaker()
        maker.turned = turned
        for part in parts { part(&maker) }
        return try maker.made()
    }

    static func main() async throws {
        clear()
        var sync = await open()
        // The phone is held 1.4 above the floor when a scan begins, and that is zero.
        let entrance = try made { ground(&$0, -1.4) }, upper = try made(turned: 90) { above(&$0, -1.4) }
        let both = try made({ ground(&$0, -1.4) }, { above(&$0, 1.3) })

        // MARK: One floor: as if there were no houses at all
        var home = HouseInHand(sync: sync)
        home.address = "Ekvägen 4"
        try await home.add(entrance, end: nil)
        check(home.floors.count == 1 && home.name(of: home.floors[0]) == nil && home.otherWay == nil, "one sheet, without a name")
        check(Set(request(home.floors[0].file).keys) == ["scan", "roomPlan", "name"], "the request is the same as before there were floors")
        let alone = try JSONDecoder().decode(ScanPlan.self, from: ScanPlan(capturedRoom: entrance).jsonData())
        let kept = sync.queue[0].scan
        check(sync.queue.count == 1 && Array(kept.walls.prefix(alone.walls.count)) == alone.walls && kept.doors == alone.doors,
              "and the scan is not turned: \(kept.walls.count) walls of \(alone.walls.count), \(zip(kept.walls, alone.walls).first { $0 != $1 }.map { "\($0) is not \($1)" } ?? "all the same")")

        // MARK: One more, scanned by itself
        var next = home.next(.up)!
        await wait()
        check(next.goal.level == 51 && sync.queue[0].label?.house == .init(run: home.house.run, level: 50), "the first is put in a house before one goes")
        check(home.floors.count == 1 && sync.queue[0].label?.floor == nil, "and is alone in it until there is another")
        try await home.add(upper, next.goal, end: .tooHot)
        check(home.floors.map(\.level) == [50, 51] && home.floors.compactMap(home.name) == ["Entréplan", "Övervåning"], "two sheets, the lowest first")
        check(home.inFront === home.floors[1], "the new one lies in front")
        check(names(sync) == ["Entréplan", "Övervåning"] && sync.queue.allSatisfy { $0.name == "Ekvägen 4" }, "the queue says the same, with one address: \(names(sync))")
        check(home.floors.map(\.end) == [nil, .tooHot] && sync.queue.count(where: \.isPartial) == 1, "only the one that was cut off is partial")
        // Held a quarter turn another way, it lies as the floor below: its long outer wall along the same side of the page.
        func size(_ floor: HomeInHand) -> (Double, Double) {
            let points = floor.steps.now.asScanned.scan.walls.flatMap { [$0.start, $0.end] }
            return (points.map(\.x).max()! - points.map(\.x).min()!, points.map(\.y).max()! - points.map(\.y).min()!)
        }
        check(abs(size(home.floors[0]).0 - 9) < 0.1 && abs(size(home.floors[1]).0 - 9) < 0.1, "turned as the floor below: \(size(home.floors[1]))")

        // The cellar, from the upper floor: past the one that is there.
        next = home.next(.down)!
        check(next.goal.level == 49, "down from the upper floor is the cellar")
        try await home.add(try made(turned: 180) { $0.room("unidentified", 0, 0, 4, 3.4, floor: -1.4) }, next.goal, end: nil)
        check(home.floors.compactMap(home.name) == ["Källare", "Entréplan", "Övervåning"], "three floors")

        // MARK: Names, and floors that are taken away
        await home.rename(home.floors[2], to: "Vind")
        check(names(sync) == ["Entréplan", "Källare", "Vind"], "a name of one's own")
        await home.comeIn(on: home.floors[0])
        check(home.floors.map(\.level) == [50, 51, 52] && names(sync) == ["Entréplan", "Plan 2", "Vind"], "began in the cellar, which is where one comes in: \(names(sync))")
        await home.remove(home.floors[1])
        check(home.floors.count == 2 && sync.queue.count == 2 && names(sync) == ["Entréplan", "Vind"], "one floor is taken away: \(names(sync))")
        home.address = "Ekvägen 6"
        await wait()
        check(sync.queue.allSatisfy { $0.name == "Ekvägen 6" && $0.label != nil }, "a new address for all of them, and they are still in the house")
        home.floors[1].turn()
        await wait()
        check(names(sync) == ["Entréplan", "Vind"] && sync.queue.contains { $0.scan == written(home.floors[1]) }, "turned by hand, and written")

        // MARK: The app is closed
        sync = await open()
        home = HouseInHand(sync.queue[0], sync: sync)
        check(home.floors.map(\.level) == [50, 52] && home.floors.compactMap(home.name) == ["Entréplan", "Vind"] && home.address == "Ekvägen 6", "opened again with both floors")
        try await home.save()
        check(sync.queue.count == 2 && sync.queue.allSatisfy(\.isSaved), "all of them are sent")
        let shared = home.floors.flatMap(\.shared)
        check(!shared.isEmpty && shared.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }, "with files to share by hand")
        await home.throwAway()
        check(sync.queue.isEmpty && !shared.contains { FileManager.default.fileExists(atPath: $0.path) }, "all of them are thrown away, also what was to be shared")

        // It is closed in the middle of the second floor.
        if ScanParts.drafts {
            home = HouseInHand(sync: sync)
            home.address = "Ekvägen 4"
            try await home.add(entrance, end: nil)
            next = home.next(.up)!
            await wait()
            let walk = ScanWalk(draft: DraftKeeper(in: DraftFolder(folder: drafts), pause: 0))
            (walk.draft.name, walk.draft.beside) = ("Ekvägen 4", next.beside)
            walk.saw(upper)
            await wait()
            sync = await open()
            await sync.keepLeftOvers(from: DraftFolder(folder: drafts))
            check(names(sync) == ["Entréplan", "Övervåning"] && Set(sync.queue.map(\.label?.house.run)).count == 1, "what was scanned until then is in the same house: \(names(sync))")
            check(HouseInHand(sync.queue[0], sync: sync).floors.count == 2, "and both are opened")
            await sync.keepLeftOvers(from: DraftFolder(folder: drafts))
            check(sync.queue.count == 2, "once")
            for scan in sync.queue { await sync.discard(scan.file) }
        }

        if ScanParts.floors {
            try await climb(sync, entrance, both)
        } else {
            // Switched off: one sheet with everything, and nobody is told of floors.
            home = HouseInHand(sync: sync)
            try await home.add(both, end: nil)
            check(home.floors.count == 1 && home.otherWay == nil && home.floors[0].note == nil, "one sheet, and no way to divide it")
            await home.throwAway()
        }

        // MARK: Another room on the same floor
        home = HouseInHand(sync: sync)
        home.address = "Ekvägen 4"
        // The kitchen and the bathroom, and then the living room from the kitchen.
        func part(turned: Double = 0, _ rooms: Set<String>) throws -> CapturedRoom {
            var maker = RoomMaker()
            maker.turned = turned
            if rooms.contains("kitchen") {
                maker.room("kitchen", 0, 0, 4, 3.4, floor: -1.4)
                maker.window((1.5, 0), (2.9, 0), in: maker.walls[0]["identifier"] as! String, low: -0.5)
            }
            if rooms.contains("bathroom") { maker.room("bathroom", 0, 3.4, 2, 2.6, floor: -1.4) }
            if rooms.contains("livingRoom") { maker.room("livingRoom", 4, 0, 5, 6, floor: -1.4) }
            return try maker.made()
        }
        try await home.add(try part(["kitchen", "bathroom"]), end: .tooLarge)
        next = home.nextRoom()!
        check(next.goal.level == 50 && next.goal.onto === home.floors[0], "more of the floor that lies in front")
        try await home.add(try part(turned: 130, ["kitchen", "livingRoom"]), next.goal, end: nil)
        check(home.joining != nil && home.floors.count == 2 && sync.queue.count == 2, "both are on the disk while it is asked whether it lies right")
        check(home.floors.compactMap(home.name) == ["Del 1", "Del 2"], "each with a sheet: \(home.floors.compactMap(home.name))")
        home.tryNextPlace()
        while home.joining!.index != 0 { home.tryNextPlace() }
        // Closed in the middle of the question: two sheets, and the question can be asked again.
        sync = await open()
        home = HouseInHand(sync.queue[0], sync: sync)
        check(home.floors.count == 2 && home.whole(of: home.floors[1]) === home.floors[0] && home.whole(of: home.floors[0]) == nil, "the two parts are still there")
        await home.fit(home.floors[1], on: home.floors[0])
        check(home.joining != nil, "and are laid on each other again")
        await home.accept()
        check(home.joining == nil && home.floors.count == 1 && sync.queue.count == 1, "one sheet, and one scan that waits")
        check(home.floors[0].steps.now.scan.rooms.count == 3 && sync.queue[0].scan == written(home.floors[0]), "with three rooms: \(home.floors[0].steps.now.scan.rooms.map(\.name))")
        check(home.floors[0].end == nil && !sync.queue[0].isPartial && sync.queue[0].name == "Ekvägen 4", "nothing is missing any more, and the address is there")
        check(abs((home.floors[0].facts.area ?? 0) - 48.8) < 2 || !ScanParts.glass, "about 49 m²: \(home.floors[0].facts.area ?? 0)")

        // A room of another home: beside the other, and that is said.
        var other = RoomMaker()
        other.room("bedroom", 0, 0, 2.9, 7.7, floor: -1.4)
        other.room("unidentified", 2.9, 0, 1.3, 2.2, floor: -1.4)
        try await home.add(try other.made(), home.nextRoom()!.goal, end: nil)
        if home.joining == nil {
            check(home.floors.count == 2 && home.floors[1].note != nil, "it does not fit, and lies on a sheet of its own")
        } else {
            home.keepApart()
            check(home.floors.count == 2 && sync.queue.count == 2, "kept apart")
        }
        await home.remove(home.floors[1])
        // No room for the joined one: both parts are as they were.
        try await home.add(try part(turned: 30, ["livingRoom", "kitchen"]), home.nextRoom()!.goal, end: nil)
        if home.joining != nil {
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: queue.path)
            await home.accept()
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: queue.path)
            check(home.floors.count == 2 && sync.queue.count == 2 && home.floors[1].note != nil, "both parts are there when the joined one cannot be written")
        }

        // MARK: No room on the phone
        await home.throwAway()
        home = HouseInHand(sync: sync)
        try await home.add(entrance, end: nil)
        next = home.next(.up)!
        try await home.add(upper, next.goal, end: nil)
        let there = home.floors.map(\.file)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: queue.path)
        do {
            try await home.add(entrance, home.next(.down)!.goal, end: nil)
            check(false, "it cannot be written")
        } catch {}
        check(home.floors.map(\.file) == there && home.house.floors.count == 2 && sync.queue.count == 2, "what was there is as it was")
        await home.divide(.whole)
        check(home.floors.map(\.file) == there && sync.queue.count == 2, "nor is anything lost when it cannot be divided")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: queue.path)
        try await home.add(entrance, home.next(.down)!.goal, end: nil)
        check(home.floors.count == 3 && sync.queue.count == 3, "and it can be tried again")

        // MARK: One floor, saved
        await home.throwAway()
        home = HouseInHand(sync: sync)
        home.address = "Ekvägen 9"
        try await home.add(entrance, end: nil)
        let file = home.id
        try await home.save()
        let whole = request(file)
        check(whole["house"] as? [String: AnyHashable] == ["run": home.house.run, "level": 50] && whole["floor"] == nil && home.id == home.house.run,
              "it is a house with one floor, which has no name")

        clear()
        print("HouseCheck: OK")
        exit(0)
    }

    // MARK: Up the stairs in one scan
    static func climb(_ sync: Sync, _ entrance: CapturedRoom, _ both: CapturedRoom) async throws {
        var home = HouseInHand(sync: sync)
        try await home.add(both, end: nil)
        check(home.floors.map(\.level) == [50, 51] && home.floors.map { $0.steps.now.asScanned.scan.walls.count } == [12, 8], "a sheet for each floor")
        check(home.inFront === home.floors[0] && names(sync) == ["Entréplan", "Övervåning"], "the one it began on lies in front")
        check(home.floors.map(\.facts.rooms) == [1, 2] && home.floors.map(\.facts.hasKitchen) == [true, false] && home.floors.allSatisfy { ($0.facts.height ?? 0) > 2.3 }, "and says what is on it")
        check(Set(sync.queue.map(\.file)).count == 2 && Set(sync.queue.map { $0.file.prefix { $0.isNumber } }).count == 2, "kept within the same moment, and in order")
        check(home.otherWay?.cut == .whole, "it can be laid together again")
        await home.divide(home.otherWay!.cut)
        check(home.floors.count == 1 && sync.queue.count == 1 && home.floors[0].steps.now.asScanned.scan.walls.count == 20, "one sheet with everything")
        check(sync.queue[0].label == nil && home.name(of: home.floors[0]) == nil, "and it is a home with one floor")
        await home.divide(home.otherWay!.cut)
        check(home.floors.count == 2 && names(sync) == ["Entréplan", "Övervåning"], "and divided again")
        // Pressed at the same time: nothing is sent halfway, and what is thrown away does not come back.
        let (quick, cut) = (home, home.otherWay!.cut)
        async let laid: Void = quick.divide(cut)
        async let sent: Void = quick.save()
        _ = try await (laid, sent)
        check(sync.queue.map(\.file).sorted() == home.floors.map(\.file).sorted() && sync.queue.allSatisfy(\.isSaved), "all that is on the page is sent, and nothing else")
        for scan in sync.queue { await sync.discard(scan.file) }
        home = HouseInHand(sync: sync)
        try await home.add(both, end: nil)
        let thrown = home
        async let again: Void = thrown.divide(cut)
        async let gone: Void = thrown.throwAway()
        _ = await (again, gone)
        check(sync.queue.isEmpty, "\(sync.queue.count) came back")
        home = HouseInHand(sync: sync)
        try await home.add(both, end: nil)
        // The draft of such a scan has both floors, too.
        let climbed = ScanWalk(draft: DraftKeeper(in: DraftFolder(folder: drafts), pause: 0))
        climbed.saw(both)
        await wait()
        let left = await DraftFolder(folder: drafts).leftOvers()
        check(!ScanParts.drafts || left.count == 1 && left[0].draft.floors.map(\.walls.count) == [12, 8] && left[0].draft.began == 0, "a draft of two floors")
        await climbed.finish()

        // MARK: Started at the foot of the stairs
        await home.throwAway()
        home = HouseInHand(sync: sync)
        try await home.add(entrance, end: nil)
        var next = home.next(.up)!
        try await home.add(try made(turned: 45, { $0.room("bathroom", 0, 3.4, 2, 2.6, floor: -1.4) }, { above(&$0, 1.3) }), next.goal, end: nil)
        check(home.floors.map(\.level) == [50, 50, 51] && home.floors.map(\.part) == [nil, 2, nil], "nothing is thrown away: \(home.floors.map(\.level))")
        check(home.inFront === home.floors[2] && home.floors[1].note != nil && home.floors[2].note != nil && sync.queue.count == 3, "and it is said, on both")
        check(home.whole(of: home.floors[1]) === home.floors[0], "it can be put together with the entrance floor")
        await home.remove(home.floors[1])
        check(home.floors.map(\.level) == [50, 51] && names(sync) == ["Entréplan", "Övervåning"], "or be taken away: \(names(sync))")

        // A closet that nobody had opened before is not lost with that piece.
        await home.throwAway()
        home = HouseInHand(sync: sync)
        try await home.add(entrance, end: nil)
        next = home.next(.up)!
        try await home.add(try made({
            $0.room("kitchen", 0, 0, 4, 3.4, floor: -1.4)
            $0.room("unidentified", 2, 3.4, 1, 1.2, floor: -1.4)
        }, { above(&$0, 1.3) }), next.goal, end: nil)
        check(home.floors.map(\.level) == [50, 50, 51] && home.floors[1].steps.now.scan.rooms.count == 2, "the closet is on a sheet: \(home.floors.map { ($0.level, $0.steps.now.scan.rooms.count) })")

        // From the upper floor on up to the attic. The upper floor is small and lies as a part of the one below it.
        await home.throwAway()
        home = HouseInHand(sync: sync)
        try await home.add(entrance, end: nil)
        next = home.next(.up)!
        let small = try made({ $0.room("kitchen", 0, 0, 4, 3.4, floor: -1.4) }, { $0.room("bedroom", 4, 0, 5, 3.4, floor: 1.3) })
        try await home.add(small, next.goal, end: nil)
        check(home.floors.map(\.level) == [50, 50, 51] && home.mayBeApart(home.floors[1]) && !home.mayBeApart(home.floors[2]), "taken for a piece of the entrance floor: \(home.floors.map(\.level))")
        await home.setApart()
        check(home.floors.map(\.level) == [50, 51, 52] && home.floors.allSatisfy { $0.part == nil && !home.mayBeApart($0) }, "and it is a floor of its own")
        check(names(sync) == ["Entréplan", "Plan 2", "Plan 3"] && sync.queue.count == 3, "three floors: \(names(sync))")
        await home.throwAway()
    }
}

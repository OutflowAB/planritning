import Foundation
import Observation
import RoomPlan

/// The home that has just been scanned, with every floor of it. Most homes have one, and then nothing here is seen. It is
/// saved as a house all the same, without a name for its floor: the web shows such a house as any other plan, and has something to add
/// another floor to.
@Observable
final class HouseInHand {
    private(set) var house = House()
    /// The lowest first.
    private(set) var floors: [HomeInHand] = []
    /// The one that lies in front.
    var shown: HomeInHand.ID?
    var inFront: HomeInHand? { floors.first { $0.id == shown } ?? floors.first }
    /// One for all the floors. Nil for as long as nobody knows it.
    var address: String? {
        didSet {
            guard address != oldValue else { return }
            Task { for floor in floors where !floor.isThrown { try? await sync.name(floor.file, address) } }
        }
    }

    /// What the home is called in the list of plans (`Home.all`).
    var id: String { floors.lazy.compactMap { self.told[$0.id]?.house.run }.first ?? floors.first?.file ?? "" }

    @ObservationIgnored private let sync: Sync
    /// What the queue has been told of each. Nothing before it is saved, for a home with one floor that nobody has added to.
    @ObservationIgnored private var told: [HomeInHand.ID: House.Label] = [:]
    /// The last walk, for as long as it can be divided another way.
    private var walked: Walked?
    /// A second press while the first is being written changes nothing.
    @ObservationIgnored private var isBusy = false

    private struct Walked {
        var room: CapturedRoom
        var goal: Goal?
        var end: ScanEnd?
        var files: [HomeInHand.ID]
        var cut: StoreySplit.Cut
        var isSplit, hasOther: Bool
        /// A part of it was taken for a floor that was there already, and may as well be one of its own.
        var mayBeApart = false
    }

    init(sync: Sync) { self.sync = sync }

    /// A scan that lies on the phone, with the other floors of the same house that do.
    init(_ scan: Outbox.Waiting, sync: Sync) {
        (self.sync, address) = (sync, scan.name)
        let all = scan.label.map { own in
            sync.queue.filter { $0.file == scan.file || $0.label?.house.run == own.house.run && !$0.isSaved }
        } ?? [scan]
        if let known = House.all(of: all.compactMap(\.label)).first { house = known }
        floors = all.map { scan in
            HomeInHand(
                file: scan.file, sheet: scan.sheet, level: scan.label?.house.level ?? House.entrance, part: scan.label?.part,
                end: scan.isPartial ? .somethingElse : nil, shared: Self.toShare(scan.sheet), sync: sync
            )
        }
        for scan in all { told[scan.file] = scan.label }
        order()
        shown = scan.file
    }

    private func order() { floors.sort { ($0.level, $0.part ?? 1) < ($1.level, $1.part ?? 1) } }

    /// To share by hand. Each in a folder of its own, for two scans from the same minute have the same name. It is no matter if there
    /// is no room for them.
    private static func toShare(_ sheet: SheetPlan, _ room: CapturedRoom? = nil) -> [URL] {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if let files = room.flatMap({ try? ScanFiles(room: $0) }) {
                return try [files.plan, files.roomPlan].map { file in
                    let place = folder.appending(path: file.lastPathComponent)
                    try FileManager.default.moveItem(at: file, to: place)
                    return place
                }
            }
            let file = folder.appending(path: "skanning.json")
            try sheet.jsonData().write(to: file)
            return [file]
        } catch {
            return []
        }
    }

    // MARK: Names

    /// What stands under the sheet. Nil when there is one floor, for there it says nothing.
    func name(of floor: HomeInHand) -> String? { floors.count > 1 ? label(of: floor).floor ?? "Del 1" : nil }

    private func label(of floor: HomeInHand) -> House.Label {
        floor.part.map { house.label(ofPart: $0, of: floor.level) } ?? house.label(of: floor.level)
    }

    /// Nothing gives back the name that follows from which floors there are.
    func rename(_ floor: HomeInHand, to name: String?) async {
        house.rename(floor.level, to: name)
        await tell()
    }

    /// For somebody who began upstairs. The other floors are counted from here.
    func comeIn(on floor: HomeInHand) async {
        let step = House.entrance - floor.level
        house.rename(floor.level, to: nil)
        if house.entrance(is: floor.level) { for floor in floors { floor.level += step } }
        await tell()
    }

    /// Another floor may have changed what the others are called. A name that could not be written now is written when they are sent.
    private func tell() async {
        for floor in floors {
            let label = label(of: floor)
            guard told[floor.id] != label, (try? await sync.label(floor.file, label)) != nil else { continue }
            told[floor.id] = label
        }
    }

    // MARK: More of it

    /// Where one is going.
    struct Goal {
        /// Up or down the stairs. Nil for more of the same floor.
        var way: House.Way?
        let level: Int
        /// The sheet that the new part belongs on.
        var onto: HomeInHand?
    }

    /// On the way to another floor, or to more of one that is here.
    struct Next {
        let house: HouseInHand
        let goal: Goal
        /// For the draft: should the app be closed on the way, the two find each other again (`Sync.keepLeftOvers`).
        var beside: Data? { try? JSONEncoder().encode(House.Label.Place(run: house.house.run, level: goal.level)) }
    }

    /// Nil when there are no more to give.
    func next(_ way: House.Way) -> Next? {
        guard let from = inFront?.level, let level = house.level(way, from: from) else { return nil }
        prepare()
        return Next(house: self, goal: Goal(way: way, level: level))
    }

    /// "Ett rum till", on the floor that lies in front.
    func nextRoom() -> Next? {
        guard let inFront else { return nil }
        prepare()
        return Next(house: self, goal: Goal(level: inFront.level, onto: inFront))
    }

    /// The scans are compared with each other from now on, so they lie along the page as the web will lay them.
    private func prepare() {
        for floor in floors { floor.steps.lay { $0.moved(FloorTurn.square) } }
        Task { await tell() }
    }

    /// "Klar". When this is done everything is on the phone's disk, or nothing of it is and it can be tried again. A walk up or down
    /// the stairs gives a sheet for each floor.
    func add(_ room: CapturedRoom, _ goal: Goal? = nil, end: ScanEnd?) async throws { try await add(room, goal, .best, end: end, insteadOf: []) }

    /// Nothing is changed here before the new sheets are safe, and those they come instead of are let go of last. All that was scanned
    /// gets a sheet. With `isApart` it is not looked for among the floors that are there already.
    private func add(
        _ room: CapturedRoom, _ goal: Goal?, _ cut: StoreySplit.Cut, isApart: Bool = false, end: ScanEnd?, insteadOf old: [HomeInHand]
    ) async throws {
        let scan = await Task.detached { ScannedStoreys(room, cut) }.value
        let stay = floors.filter { floor in !old.contains { $0 === floor } }
        let known = stay.filter { $0.part == nil }.map { (level: $0.level, plan: $0.steps.now.asScanned.scan) }
        let plans = scan.plans, went = scan.floors.count
        let (asked, way, isMore) = (goal?.level ?? House.entrance, goal?.way, goal?.onto != nil)
        let (levels, turn) = await Task.detached {
            let (levels, isAgain) = House.places(of: plans, began: scan.began, known: isMore || isApart ? [] : known, asked: asked, going: way)
            // One turn for all that was seen in one walk.
            let new = levels.indices.filter { !isAgain[$0] }.map { (level: levels[$0], plan: plans[$0]) }
            return (levels, FloorTurn.find(new, beside: known))
        }.value

        // A home with one floor is left as it was scanned. Several of them lie along the page, turned as much.
        let isAlone = went == 1 && known.isEmpty
        let sheets = levels.indices.map { index in
            let grounds = isAlone ? HomeFacts.floors(of: scan.floors[0].room) : scan.surfaces[index]
            let sheet = SheetPlan(isAlone ? scan.floors[0].plan : plans[index], floors: grounds.isEmpty ? nil : grounds)
            return turn.map { turn in sheet.moved { FloorTurn.quarterTurned($0, turn.quarters) } } ?? sheet
        }
        var house = house
        for floor in old where !stay.contains(where: { $0.level == floor.level }) { house.remove(floor.level) }
        let labels = house.take(levels, among: stay.map(label))

        var files: [String] = []
        do {
            for index in levels.indices {
                files.append(try await sync.keep(
                    scan: sheets[index].jsonData(), roomPlan: try? JSONEncoder().encode(scan.floors[index].room), name: address,
                    label: isAlone ? nil : labels[index], isPartial: end != nil
                ))
            }
        } catch {
            for file in files { await sync.discard(file) }
            throw error
        }

        self.house = house
        // Another sheet of a floor that was there already, and nobody has asked for it.
        let twice = isMore ? [] : levels.indices.filter { labels[$0].part != nil }
        func name(_ index: Int) -> String { house.shownName(of: levels[index]) ?? "Entréplan" }
        let note = note(of: scan, isMore ? nil : turn) ?? twice.first.map { "\(name($0)) kom med en gång till, på ett eget blad." }
        floors = stay + levels.indices.map { index in
            HomeInHand(
                file: files[index], sheet: sheets[index], level: levels[index], part: labels[index].part, height: scan.facts[index].height, end: end,
                note: twice.contains(index) ? "Ser ut att vara \(name(index)) igen. Sätt ihop eller ta bort i menyn." : note,
                shared: Self.toShare(sheets[index], scan.floors[index].room), sync: sync
            )
        }
        if !isAlone { for (file, label) in zip(files, labels) { told[file] = label } }
        order()
        shown = floors.first { files.contains($0.file) && $0.level == asked }?.id ?? files.first
        let own = House.levels(of: went, began: scan.began, at: asked)
        walked = Walked(
            room: room, goal: goal, end: end, files: files, cut: cut, isSplit: went > 1, hasOther: scan.hasOther,
            mayBeApart: !twice.isEmpty && !own.contains { level in stay.contains { $0.level == level } }
        )
        for floor in old {
            (floor.isThrown, told[floor.file]) = (true, nil)
            await sync.discard(floor.file)
        }
        if !isAlone { await tell() }
        if let onto = goal?.onto, let part = floors.first(where: { files.contains($0.file) && $0.level == asked }) { await fit(part, on: onto) }
    }

    // MARK: Two parts of the same floor

    /// Where a new part may lie on the sheet it belongs on. Both have a sheet of their own until somebody has said that it is right.
    struct Joining {
        let first, second: HomeInHand
        /// The likeliest first. Never empty.
        let places: [ScanJoin.Place]
        private(set) var index = 0
        private(set) var joined: SheetPlan.Joined

        init(_ first: HomeInHand, _ second: HomeInHand, _ places: [ScanJoin.Place]) {
            (self.first, self.second, self.places) = (first, second, places)
            joined = first.steps.now.joined(with: second.steps.now, at: places[0])
        }

        mutating func tryNext() {
            index = (index + 1) % places.count
            joined = first.steps.now.joined(with: second.steps.now, at: places[index])
        }
    }
    private(set) var joining: Joining?

    /// The sheet that a part of the same floor belongs on.
    func whole(of part: HomeInHand) -> HomeInHand? {
        part.part == nil ? nil : floors.first { $0.level == part.level && ($0.part ?? 1) < (part.part ?? 1) }
    }

    /// When it cannot be seen where it belongs it stays beside the other, and that is said.
    func fit(_ second: HomeInHand, on first: HomeInHand) async {
        let (new, old) = (second.steps.now, first.steps.now)
        let places = await Task.detached { old.places(of: new) }.value
        shown = second.id
        if places.isEmpty { second.say("Det syns inte var den hör hemma. Den ligger på ett eget blad.") } else { joining = Joining(first, second, places) }
    }

    func tryNextPlace() { joining?.tryNext() }
    func keepApart() { joining = nil }

    /// "Ja". The joined sheet is on the disk before the two parts are let go.
    func accept() async {
        guard let joining, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        let (first, second) = (joining.first, joining.second), sheet = joining.joined.sheet
        // RoomPlan's own data is of one scan and not of two, so none goes along. What the first one lacked may be what was scanned now.
        guard let file = try? await sync.keep(scan: sheet.jsonData(), roomPlan: nil, name: address, label: label(of: first), isPartial: second.end != nil) else {
            self.joining = nil
            return second.say("Telefonen är full. Delarna ligger kvar på varsitt blad.")
        }
        let whole = HomeInHand(
            file: file, sheet: sheet, level: first.level, part: first.part, height: first.facts.height ?? second.facts.height, end: second.end,
            shared: Self.toShare(sheet), sync: sync
        )
        told[file] = label(of: first)
        floors = floors.filter { $0 !== first && $0 !== second } + [whole]
        order()
        (self.joining, shown, walked) = (nil, whole.id, nil)
        for part in [first, second] {
            (part.isThrown, told[part.file]) = (true, nil)
            await sync.discard(part.file)
        }
        await tell()
    }

    private func note(of scan: ScannedStoreys, _ turn: FloorTurn?) -> String? {
        if !scan.isSplit, scan.hasOther { return "Är det här två våningar? Dela upp dem i menyn." }
        if scan.isSplit, !Set(scan.doubts).isDisjoint(with: [.walls, .halfLevels, .throughFloors]) { return "Se efter att rummen ligger på rätt våning." }
        return turn?.sureness == .guess ? "Ligger våningen åt samma håll som den andra? Annars finns Vrid i menyn." : nil
    }

    // MARK: When it did not come out right

    /// The other way to divide the last walk: what lay on one sheet becomes two floors, or the floors one sheet again. Nil when
    /// there is no other, when something has been said about the sheets, or when the scan has been opened again another day.
    var otherWay: (words: String, cut: StoreySplit.Cut)? {
        guard let walked, isUntouched else { return nil }
        if walked.isSplit { return ("Lägg ihop våningarna", .whole) }
        if walked.cut == .whole { return ("Dela upp i våningar", .best) }
        return walked.hasOther ? ("Dela upp i våningar", .other) : nil
    }

    /// If it cannot be written it stays as it was.
    func divide(_ cut: StoreySplit.Cut) async { await again { try await self.add($0.room, $0.goal, cut, end: $0.end, insteadOf: $1) } }

    /// "Det är en egen våning": the last walk may have been to a floor that only looks like the one that was there.
    func mayBeApart(_ floor: HomeInHand) -> Bool { floor.part != nil && walked?.mayBeApart == true && isUntouched }
    func setApart() async { await again { try await self.add($0.room, $0.goal, $0.cut, isApart: true, end: $0.end, insteadOf: $1) } }

    /// Nothing has been said yet about the sheets of the last walk.
    private var isUntouched: Bool { walked.map { $0.files.allSatisfy { file in floors.contains { $0.file == file && !$0.steps.canUndo } } } ?? false }

    /// The last walk once more, with other sheets instead of those it gave.
    private func again(_ add: (Walked, [HomeInHand]) async throws -> Void) async {
        guard let walked, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        try? await add(walked, floors.filter { walked.files.contains($0.file) })
    }

    /// One floor of several.
    func remove(_ floor: HomeInHand) async {
        await inTurn {
            guard floors.count > 1, let place = floors.firstIndex(where: { $0 === floor }) else { return }
            floors.remove(at: place)
            (floor.isThrown, told[floor.file]) = (true, nil)
            if !floors.contains(where: { $0.level == floor.level }) { house.remove(floor.level) }
            shown = floors[min(place, floors.count - 1)].id
            await sync.discard(floor.file)
            await tell()
        }
    }

    // MARK: All of it at once

    func throwAway() async {
        await inTurn {
            for floor in floors { floor.isThrown = true }
            for floor in floors { await sync.discard(floor.file) }
        }
    }

    /// What is sent is what stands on the sheets, also if a change could not be written a moment ago. None of them goes before all
    /// are written.
    func save() async throws {
        try await inTurn {
            await tell()
            for floor in floors { try await floor.settle(name: address) }
            for floor in floors { try await sync.save(floor.file) }
        }
    }

    /// One thing at a time: what is being divided or joined is not sent, taken away or thrown away halfway.
    private func inTurn(_ work: () async throws -> Void) async rethrows {
        while isBusy { try? await Task.sleep(for: .milliseconds(20)) }
        isBusy = true
        defer { isBusy = false }
        try await work()
    }
}

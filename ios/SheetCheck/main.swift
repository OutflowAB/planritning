import Foundation

// Checks what happens when somebody presses on the sheet: glass that the scanner saw through, balconies and room names. No phone, no
// Xcode: ios/checks.sh SheetCheck

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition {
        print("FAIL (line \(line)): \(message)")
        exit(1)
    }
}
func near(_ a: Double, _ b: Double, _ tolerance: Double = 0.03) -> Bool { abs(a - b) <= tolerance }
func p(_ x: Double, _ y: Double) -> PlanPoint { PlanPoint(x: x, y: y) }
func wall(_ x: Double, _ y: Double, _ toX: Double, _ toY: Double) -> ScanPlan.Wall { .init(start: p(x, y), end: p(toX, toY)) }
func opening(_ wall: Int, _ offset: Double, _ width: Double) -> ScanPlan.Opening { .init(wall: wall, offset: offset, width: width) }
func room(_ name: String, _ x: Double, _ y: Double) -> ScanPlan.Room { .init(name: name, center: p(x, y)) }
func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> [PlanPoint] { [p(x, y), p(x + width, y), p(x + width, y + height), p(x, y + height)] }
func area(_ sheet: SheetPlan) -> Double { sheet.floors.reduce(0) { $0 + polygonArea($1) } }
func turned(_ scan: ScanPlan, _ degrees: Double, _ move: PlanPoint = p(0, 0)) -> ScanPlan {
    let (c, s) = (cos(degrees * .pi / 180), sin(degrees * .pi / 180))
    func turned(_ point: PlanPoint) -> PlanPoint { p(point.x * c - point.y * s, point.x * s + point.y * c) + move }
    var scan = scan
    scan.walls = scan.walls.map { .init(start: turned($0.start), end: turned($0.end), thickness: $0.thickness) }
    scan.rooms = scan.rooms.map { .init(name: $0.name, center: turned($0.center), outline: $0.outline?.map(turned)) }
    scan.floor = scan.floor?.map(turned)
    return scan
}

// Two rooms beside each other, 5 x 4 and 3 x 4. The front of the living room is glass, and the scanner saw through it.
let glass = ScanPlan(
    walls: [wall(0, 0, 8, 0), wall(8, 0, 8, 4), wall(5, 4, 8, 4), wall(0, 0, 0, 4), wall(5, 0, 5, 4)],
    doors: [opening(4, 1, 0.8), opening(0, 1, 0.9)], windows: [opening(2, 0.8, 1.4)], openings: [],
    rooms: [room("Vardagsrum", 2.5, 2), room("Sovrum", 6.5, 2)], objects: [], floor: box(0, 0, 8, 4)
)
func json(_ sheet: SheetPlan) throws -> [String: Any] { try JSONSerialization.jsonObject(with: sheet.jsonData()) as! [String: Any] }
let parts = SheetPlan(glass, floors: [box(0, 0, 5, 4), box(5, 0, 3, 4)])
// With glass switched off nothing is asked, and the file is the one from before: the first surface of the floor, whatever more there is.
guard ScanParts.glass else {
    let file = try json(parts)
    check(parts.scan == glass && parts.unseen.isEmpty && parts.question == nil, "the scan is left as it is")
    check((file["floor"] as? [Any])?.count == 4 && file["floors"] == nil && file["outdoors"] == nil, "nor is there anything new in the file: \(file.keys.sorted())")
    // Two scans that were put together have no first surface, and one of the two would give a wall where they meet.
    var joined = glass
    joined.floor = nil
    let both = try json(SheetPlan(joined, floors: parts.floors))
    check(both["floor"] == nil && (both["floors"] as? [Any])?.count == 2, "both surfaces of a joined sheet")
    print("SheetCheck: OK, with glass switched off")
    exit(0)
}
for degrees in [0.0, 17, 44, 45, 46, 123, 200] {
    let sheet = SheetPlan(turned(glass, degrees, p(3, -2)))
    check(sheet.unseen == [5] && near(sheet.length(of: 5), 5), "the glass is found, and nothing else: \(degrees)")
    check(sheet.answers(for: 5).likely == .window, "the windows beside it say what it is likely to be")
    check(sheet.answering(5, .window).scan.windows.last.map { near($0.width, 5) } == true, "a window all along it")
    let out = sheet.answering(5, .balcony)
    check(out.outdoors.count == 1 && near(polygonArea(out.outdoors[0].outline), 5 * 1.6, 0.05), "a balcony as wide as the glass")
    check(out.doors(outTo: out.outdoors[0]) == [5] && !out.isHome(out.outdoors[0].middle) && near(area(out), 32), "with a door out to it, outside the home")
}

// Another answer takes the place of the first, however many times, and all of it can be undone.
let asked = SheetPlan(glass)
var steps = SheetSteps(asked)
for answer in [UnseenAnswer.window, .wall, .balcony, .window, .balcony, .open] {
    steps.take(steps.now.answering(5, answer))
    let now = steps.now
    check(now.answer(to: 5) == answer && now.unseen.isEmpty && now.scan.walls.count == 6, "it is \(answer)")
    check(now.outdoors.count == (answer == .balcony ? 1 : 0) && now.scan.doors.count == (answer == .balcony ? 3 : 2), "nothing is left of the answer before \(answer)")
    check(FloorEdges.gaps(in: now.floors, walls: now.scan.walls).isEmpty, "the web closes nothing of its own")
}
for _ in 0..<6 { steps.undo() }
check(steps.now == asked && !steps.canUndo, "undone")

// Beside a balcony that is there already: the new one gets the rest of the front, and its door does not lead out to the neighbour.
var beside = glass
(beside.doors, beside.windows) = (glass.doors + [opening(2, 0.2, 0.9)], [])
let own = SheetPlan(beside).placing("Balkong", outside: opening(2, 0.2, 0.9))!, two = own.answering(5, .balcony)
check(two.outdoors.count == 2 && two.outdoors.allSatisfy { !two.doors(outTo: $0).isEmpty }, "each has a door")
check(two.answering(5, .window).outdoors == own.outdoors, "the one that was there first stays")

// Glass on both sides of a corner is one balcony round it, and it is parted when one of the answers is changed.
let corner = SheetPlan(ScanPlan(walls: [wall(0, 0, 6, 0), wall(0, 0, 0, 5)], doors: [], windows: [], openings: [], rooms: [room("Vardagsrum", 3, 2)], objects: [], floor: box(0, 0, 6, 5)))
check(corner.unseen.count == 2, "two sides")
let (one, other) = (corner.unseen.min()!, corner.unseen.max()!), round = corner.answering(one, .balcony).answering(other, .balcony)
check(round.outdoors.count == 1 && round.outdoors[0].outline.count == 6 && round.doors(outTo: round.outdoors[0]).count == 2, "one that goes round the corner, with two doors")
check(round.answering(other, .window).doors(outTo: round.answering(other, .window).outdoors[0]) == [one], "only the one side is left")
check(round.answering(other, .window).answering(one, .wall).outdoors.isEmpty, "none is left")

// Everything was seen. A balcony is put outside a door, and pulled by its edges.
var whole = glass
(whole.walls[2], whole.doors[1], whole.windows) = (wall(0, 4, 8, 4), opening(2, 1, 0.9), [opening(2, 6, 1.2), opening(1, 1, 1)])
let home = SheetPlan(whole)
check(home.unseen.isEmpty && home.question == nil, "nothing to ask about")
check(!home.hasOutside(whole.doors[0]) && home.hasOutside(whole.doors[1]) && home.hasOutside(whole.windows[0]), "an inner door leads nowhere out")
let out = home.placing("Balkong", outside: whole.doors[1])!, balcony = out.outdoors[0]
let front = out.looseSides(of: balcony).first { balcony.out(from: $0).y > 0.9 }!, end = out.looseSides(of: balcony).first { balcony.out(from: $0).x > 0.9 }!
check(out.looseSides(of: balcony).count == 3 && near(balcony.reach(of: front), 1.6) && near(balcony.reach(of: end), 4), "three sides, 4 by 1.6")
check(near(out.pulling(0, side: front, by: 0.83).reach(of: front), 2.4) && near(out.pulling(0, side: front, by: -9).reach(of: front), 0.5), "whole decimetres, and never to nothing")
let pair = out.placing("Balkong", outside: whole.windows[0])!
check(pair.pulling(0, side: end, by: 9).reach(of: end) <= 4.5, "never in over the next one")
check(balcony.being(isTerrace: true, isGlazed: true).name == "Inglasad altan", "its name follows what it is")
check(near(area(out), 32) && out.removingOutdoors(0) == home, "it is not counted in the floor, and can be taken away")

// Somebody walked out on it: a room of 3 x 1.5 with walls and a window round it.
var walked = whole
walked.walls += [wall(1, 4, 1, 5.5), wall(1, 5.5, 4, 5.5), wall(4, 5.5, 4, 4)]
walked.doors[1] = opening(2, 2, 0.9)
walked.windows = [opening(2, 6, 1.2), opening(6, 0.5, 2)]
walked.rooms.append(room("Rum", 2.5, 4.8))
walked.floor = [p(0, 0), p(8, 0), p(8, 4), p(4, 4), p(4, 5.5), p(1, 5.5), p(1, 4), p(0, 4)]
for degrees in [0.0, 31, 90, 268] {
    let named = SheetPlan(turned(walked, degrees)).naming(2, "Inglasad balkong")
    check(named.scan.walls.count == 5 && named.scan.rooms.count == 2 && named.scan.windows.count == 1 && near(area(named), 32, 0.05), "its own walls are gone, and the home is as it was: \(degrees)")
    check(named.outdoors.count == 1 && named.outdoors[0].isGlazed && near(polygonArea(named.outdoors[0].outline), 4.5, 0.05) && named.doors(outTo: named.outdoors[0]) == [2], "the balcony has its shape and its door")
}
// The railing was never seen: one answer is enough for all of it.
var open = walked
open.walls.removeLast(3)
open.windows.removeLast()
let railing = SheetPlan(open), far = railing.unseen.first { railing.length(of: $0) > 2 }!
check(railing.unseen.count == 3 && railing.answers(for: far).likely == .balcony, "three sides, and likely a balcony")
let settled = railing.answering(far, .balcony)
check(settled.unseen.isEmpty && settled.scan.walls.count == 5 && settled.outdoors.count == 1 && near(area(settled), 32, 0.05), "all three at once")
// Nothing tells it from the room inside it, so nothing is guessed: it only gets its name.
let same = ScanPlan(walls: [wall(0, 0, 5, 0), wall(5, 0, 5, 6), wall(0, 6, 5, 6), wall(0, 0, 0, 6)], doors: [], windows: [], openings: [], rooms: [room("Vardagsrum", 2.5, 2), room("Rum", 2.5, 5)], objects: [], floor: box(0, 0, 5, 6))
check(SheetPlan(same).naming(1, "Balkong").scan.walls.count == 4 && SheetPlan(same).naming(1, "Balkong").outdoors.isEmpty, "the same width as the room")
// A narrow bedroom at the end of the home is no balcony, though its window is glass that was not seen.
let narrow = ScanPlan(
    walls: [wall(0, 0, 4, 0), wall(0, 0, 0, 6), wall(4, 0, 4, 6), wall(0, 4, 4, 4)], doors: [opening(3, 1, 0.8), opening(0, 1, 0.9)], windows: [], openings: [],
    rooms: [room("Hall", 2, 2), room("Sovrum", 2, 5)], objects: [], floor: box(0, 0, 4, 6)
)
check(SheetPlan(narrow).answering(4, .balcony).scan.rooms.count == 2, "the bedroom stays")
// In between the home's own walls: the whole place, out to where they end.
let recess = ScanPlan(
    walls: [wall(0, 0, 10, 0), wall(0, 0, 0, 7), wall(10, 0, 10, 7), wall(0, 7, 4, 7), wall(4, 5, 4, 7), wall(4, 5, 8.6, 5), wall(8.6, 5, 8.6, 7), wall(8.6, 7, 10, 7)],
    doors: [opening(5, 0.3, 0.9)], windows: [], openings: [], rooms: [room("Vardagsrum", 5, 2)], objects: [],
    floor: [p(0, 0), p(10, 0), p(10, 7), p(8.6, 7), p(8.6, 5), p(4, 5), p(4, 7), p(0, 7)]
)
let filled = SheetPlan(recess).placing("Balkong", outside: recess.doors[0])!.outdoors[0].outline
check(near(filled.map(\.y).max()!, 7) && near(filled.map(\.x).min()!, 4) && near(filled.map(\.x).max()!, 8.6), "it fills the place: \(filled)")

// The scan was begun in the yard: a facade from outside, and ground that ends nowhere. There is something to ask about, and nothing breaks.
let yard = SheetPlan(ScanPlan(walls: [wall(0, 0, 8, 0)], doors: [opening(0, 3, 0.9)], windows: [], openings: [], rooms: [], objects: [], floor: box(0, 0, 8, 5)))
check(yard.unseen.count == 3 && yard.question != nil, "three sides without a wall")
for wall in yard.unseen { check(yard.answering(wall, .open).unseen.count == 2 && yard.answering(wall, .balcony).unseen.count <= 2, "each can be answered") }
// No floor, no room, one wall.
for scan in [ScanPlan(walls: [wall(0, 0, 3, 0)], doors: [], windows: [], openings: [], rooms: [], objects: []), ScanPlan(walls: [], doors: [], windows: [], openings: [], rooms: [], objects: [])] {
    let sheet = SheetPlan(scan)
    check(sheet.unseen.isEmpty && sheet.question == nil && (scan.walls.isEmpty || SheetOnPage(sheet).unseen.isEmpty), "nothing to ask about \(scan.walls.count)")
}

// Where a finger comes down, on a home that was scanned askew.
let page = SheetOnPage(SheetPlan(turned(glass, 30))), gap = page.unseen[0], middle = (gap.from + gap.to) * 0.5
check(page.target(at: middle + p(0.3, 0.2), within: 0.7) == .unseen(5) && page.target(at: p(100, 100), within: 0.7) == nil, "on the dashed line, and beside everything")
let placed = SheetOnPage(SheetPlan(turned(whole, 30)).placing("Balkong", outside: whole.doors[1])!)
check(placed.target(at: placed.outdoors[0].there.middle, within: 0.7) == .outdoors(0) && placed.home.size.x * placed.home.size.y > 40, "on the balcony, which has its place on the paper")

// The file: what is agreed with the web, and readable for the app as it was.
var file = try json(asked)
check((file["walls"] as! [[String: Any]]).map { $0["unseen"] as? Bool } == [nil, nil, nil, nil, nil, true] && file["floors"] == nil, "unseen on the wall, and nothing that is not needed")
check((file["outdoors"] as? [Any])?.isEmpty == true, "and that there is no balcony, for a file that does not say so is one from version 1.0")
let answered = asked.answering(5, .balcony)
file = try json(answered)
let written = (file["outdoors"] as! [[String: Any]])[0]
check(written["name"] as? String == "Balkong" && written["isGlazed"] as? Bool == false && written["doors"] as? [Int] == [5] && (written["outline"] as? [[Double]])?.count == 4, "the balcony: \(written)")
check(try JSONDecoder().decode(ScanPlan.self, from: answered.jsonData()).walls.count == 6, "a scan as before to whoever does not know of the rest")
let again = try JSONDecoder().decode(SheetPlan.self, from: answered.jsonData())
check(again.outdoors.count == 1 && again.unseen.isEmpty && again.scan == answered.scan, "read again, and nothing is asked twice")
// When it is saved: the balcony is on the sheet in the list and in the file one shares, and a wall nobody has seen is a wall there.
let (saved, unasked) = (SheetOnPage.finished(again), SheetOnPage.finished(asked))
check(saved.outdoors.map(\.there.name) == ["Balkong"] && saved.home.doors.count == 3 && !saved.outdoors[0].edges.isEmpty, "the balcony is there, and the door out to it")
check(unasked.unseen.isEmpty && unasked.outdoors.isEmpty && unasked.home.blocks.count > SheetOnPage(asked).home.blocks.count, "nothing is dashed, and the wall is there")
file = try json(parts)
let read = try JSONDecoder().decode(SheetPlan.self, from: parts.jsonData())
check(file["floor"] == nil && (file["floors"] as? [Any])?.count == 2 && read == parts, "two floor surfaces")
// From version 1.0, before anybody was asked.
let old = Data(#"{"version":1,"walls":[{"start":[0,0],"end":[5,0]},{"start":[5,0],"end":[5,4],"thickness":0.1}],"doors":[{"wall":0,"offset":1,"width":0.9}],"windows":[],"openings":[],"rooms":[{"name":"Kök","center":[2,2]}],"objects":[]}"#.utf8)
let first = try JSONDecoder().decode(SheetPlan.self, from: old)
check(first.scan.walls.count == 2 && first.unseen.isEmpty && first.floors.isEmpty && first.question == nil, "a scan from version 1.0")
check(first.naming(0, "Badrum").scan.rooms[0].name == "Badrum" && first.hasOutside(first.scan.doors[0]) == false, "and it can be pressed on")

// On the phone: every press is written down, and what is sent is what stands on the sheet.
nonisolated final class Settings: UserDefaults, @unchecked Sendable {
    override func object(forKey key: String) -> Any? { nil }
    override func string(forKey key: String) -> String? { nil }
    override func bool(forKey key: String) -> Bool { false }
    override func set(_ value: Any?, forKey key: String) {}
    override func removeObject(forKey key: String) {}
}
let folder = URL(filePath: CommandLine.arguments[1])
func open(_ folder: URL) -> Sync {
    Sync(outbox: Outbox(folder: folder), about: AboutPhone(name: "", model: "", systemVersion: "", appVersion: ""), kept: Settings(), keychain: Keychain(service: "arkprov"), hasOwnServer: false)
}
let sync = open(folder), raw = Data(#"{"stort":"råa, \"scan\": data"}"#.utf8)
let kept = try await sync.keep(scan: asked.jsonData(), roomPlan: raw, name: "Ekvägen 4 \"scan\":", isPartial: false)
let shared = folder.appending(path: "delad.json")
let hand = HomeInHand(file: kept, sheet: asked, height: 2.4, shared: [shared], sync: sync)
check(hand.facts.words?.replacing("\u{a0}", with: " ") == "2 rum, ca 32 m², takhöjd 2,4 m", "what stands under it: \(hand.facts.words ?? "-")")
hand.steps.take(hand.steps.now.naming(1, "Kontor"))
hand.steps.take(hand.steps.now.answering(5, .balcony))
try await Task.sleep(for: .milliseconds(200))
var waiting = await open(folder).waitingNow()
check(waiting.sheet.scan == hand.steps.now.scan && waiting.sheet.outdoors.count == 1 && waiting.name == "Ekvägen 4 \"scan\":", "also after the app has been closed")
check(try JSONDecoder().decode(SheetPlan.self, from: Data(contentsOf: shared)).outdoors.count == 1, "and in the file one shares by hand")
hand.steps.undo()
try await hand.settle(name: "Ekvägen 5")
waiting = await open(folder).waitingNow()
check(waiting.sheet.unseen == [5] && waiting.name == "Ekvägen 5" && waiting.scan.rooms[1].name == "Kontor", "the last word before it is sent")
let body = try Data(contentsOf: folder.appending(path: "\(kept).kept")), request = try JSONSerialization.jsonObject(with: body) as? [String: Any]
check(body.range(of: raw) != nil && request?["roomPlan"] != nil, "RoomPlan's own data is untouched")
hand.isThrown = true
hand.steps.take(asked.answering(5, .wall))
try await Task.sleep(for: .milliseconds(100))
waiting = await open(folder).waitingNow()
check(waiting.sheet.unseen == [5], "nothing is written about what is thrown away")
print("SheetCheck: OK")
exit(0)

extension Sync {
    /// The only one that waits.
    func waitingNow() async -> Outbox.Waiting {
        sendNow()
        for _ in 0..<100 where queue.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        return queue[0]
    }
}

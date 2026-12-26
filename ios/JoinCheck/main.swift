import Foundation

// Checks "Ett rum till": where a second scan is laid on the first, and what becomes of the sheet. It cannot check what RoomPlan sees
// when it begins in a room that has been scanned before: that has to be tried on a phone.
nonisolated(unsafe) var failures = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if !ok {
        failures += 1
        print("  FAILED line \(line): \(what)")
    }
}

/// How far wrong the place lays the middles of the second scan's rooms, in metres. Both scans say which rooms they saw, in order.
func wrong(_ place: ScanJoin.Place, _ second: ScanPlan, _ seen: [Int], in home: Home, turned: Double, from start: P) -> Double {
    zip(second.rooms, seen).map { room, index in
        let point = home.rooms[index].middle - start, (cos, sin) = (cos(turned * .pi / 180), sin(turned * .pi / 180))
        return (place.onFirst(room.center) - P(x: point.x * cos - point.y * sin, y: point.x * sin + point.y * cos)).length
    }.max()!
}

/// A wall of the first scan may go on where that scan ended. It is never moved aside, and nothing is taken from it.
func stays(_ old: ScanPlan.Wall, _ new: ScanPlan.Wall) -> Bool {
    let run = old.end - old.start, along = run * (1 / run.length), ends = [new.start - old.start, new.end - old.start]
    let reach = ends.map { $0.dot(along) }
    return ends.allSatisfy { abs($0.cross(along)) < 0.001 } && reach[0] < 0.001 && reach[1] > run.length - 0.001
}

var dice = Dice(state: 42)

// MARK: Two parts of the same home

/// The first scan, the room one begins in again, and what is new.
let walks: [(Home, first: [Int], second: [Int])] = [
    (flat, [0, 1, 4], [0, 2]), (flat, [0, 1, 2, 4], [2, 3]), (flat, [0, 1], [0, 4]), (villa, [0, 1, 7], [1, 2, 3]), (villa, [0, 1, 2, 3, 7], [0, 4, 5, 6]),
    (villa, [0, 4], [4, 5, 6]), (large, Array(0..<10), [5, 10, 11, 12]), (large, Array(0..<15), [10, 15, 16, 17, 18, 19]),
]
var (right, count, sureWrong, slowest) = (0, 0, 0, Duration.zero)
for (home, first, second) in walks {
    for _ in 0..<12 {
        let (turned, start) = (dice.between(-180, 180), P(x: 5, y: 3))
        let here = home.scan(first, turned: turned, from: start, &dice)
        let there = home.scan(second, turned: dice.between(-180, 180), from: P(x: 1, y: 6), &dice)
        let began = ContinuousClock.now, answer = ScanJoin.find(there, on: here)
        slowest = max(slowest, began.duration(to: .now))
        count += 1
        let isRight = answer.places.first.map { wrong($0, there, second, in: home, turned: turned, from: start) < 0.3 } ?? false
        if isRight { right += 1 } else if answer.isSure { sureWrong += 1 }
        guard isRight else { continue }
        let joined = ScanJoin.join(there, to: here, at: answer.places[0]).plan
        let all = Set(first + second)
        check(zip(here.walls, joined.walls).allSatisfy(stays), "\(home.name): the first scan is not moved")
        check(joined.rooms.count == all.count, "\(home.name): \(joined.rooms.count) rooms instead of \(all.count)")
    }
}
print("  joined: \(right) of \(count) at the right place, the slowest in \(slowest.formatted(.units(allowed: [.milliseconds])))")
check(right * 100 >= count * 95, "most of them are found")
check(sureWrong == 0, "a wrong one is never sure")
// Not optimised here, as it is in the app.
check(slowest < .seconds(3), "nobody waits long, also in a home with fifteen rooms: \(slowest)")

// MARK: What does not belong together

var (shown, sure) = (0, 0)
for _ in 0..<40 {
    let one = flat.scan([0, 1, 2], turned: dice.between(-180, 180), from: P(x: 0, y: 0), &dice)
    let other = villa.scan([[1, 2], [4, 5, 6], [0, 7]][Int(dice.between(0, 2.99))], turned: dice.between(-180, 180), from: P(x: 0, y: 0), &dice)
    let answer = ScanJoin.find(other, on: one)
    if answer.fits { shown += 1 }
    if answer.isSure { sure += 1 }
}
print("  another home: a place is shown for \(shown) of 40, sure \(sure)")
check(sure == 0 && shown <= 8, "a part of another home")

// One of ten equal rooms: all of them are as likely, and none may be sure.
for room in [2, 4, 7] {
    let here = hotel.scan([0, room, room + 1], turned: 20, from: P(x: 0, y: 0), &dice, misses: 0), there = hotel.scan([room], turned: -50, from: P(x: 0, y: 0), &dice, misses: 0)
    check(!ScanJoin.find(there, on: here).isSure, "one of several equal rooms is not sure")
}

// The same rooms once more, and a home mirrored: nothing is ever laid the wrong way round.
let again = ScanJoin.find(flat.scan([0, 1], turned: 80, from: P(x: 1, y: 1), &dice), on: flat.scan([0, 1, 2], turned: 0, from: P(x: 0, y: 0), &dice))
check(!again.isSure, "nothing new is not sure")
let mirrored = ScanJoin.find(villa.mirrored.scan([4, 5, 6], turned: 10, from: P(x: 0, y: 0), &dice, misses: 0), on: villa.scan([0, 1, 4], turned: 0, from: P(x: 0, y: 0), &dice, misses: 0))
check(!mirrored.isSure, "a mirrored part is not sure")

// Next to nothing.
let wall = ScanPlan(walls: [.init(start: P(x: 0, y: 0), end: P(x: 3, y: 1.7))], doors: [], windows: [], openings: [], rooms: [], objects: [])
let nothing = ScanPlan(walls: [], doors: [], windows: [], openings: [], rooms: [], objects: [])
let whole = flat.scan([0, 1, 2, 3, 4], turned: 0, from: P(x: 0, y: 0), &dice)
for part in [wall, nothing] { check(!ScanJoin.find(part, on: whole).fits && !ScanJoin.find(whole, on: part).fits, "one wall or nothing has no place") }

// MARK: The sheets

let start = P(x: 0, y: 0)
let left = SheetPlan(flat.scan([0, 1], turned: 0, from: start, &dice, noise: 0, misses: 0)), more = SheetPlan(flat.scan([0, 2], turned: 90, from: P(x: 4, y: 6), &dice, noise: 0, misses: 0), floors: [])
let place = left.places(of: more)
check(!place.isEmpty, "the sheets are laid on each other")
let joined = left.joined(with: more, at: place[0])
check(joined.sheet.scan.rooms.map(\.name).sorted() == ["Hall", "Kök", "Vardagsrum"], "three rooms on one sheet: \(joined.sheet.scan.rooms.map(\.name))")
let new = joined.added.reduce(0) { $0 + ($1.to - $1.from).length }
check(new > 12 && new < 22, "the living room's walls are the new ones, \(new) m")
check(joined.added.allSatisfy { max($0.from.y, $0.to.y) > 3.7 }, "and they are where the living room is")
// A third part on what has been joined already.
let third = SheetPlan(flat.scan([2, 3], turned: -140, from: P(x: 2, y: 2), &dice, noise: 0.01, misses: 0))
let last = joined.sheet.places(of: third)
check(!last.isEmpty && joined.sheet.joined(with: third, at: last[0]).sheet.scan.rooms.count == 4, "a third part")
// What has been said about the first one stays: a balcony and a name.
var said = left.naming(1, "Köket")
said.outdoors = [Outdoors(name: "Balkong", outline: [P(x: 0.5, y: -1.5), P(x: 3, y: -1.5), P(x: 3, y: 0), P(x: 0.5, y: 0)], isGlazed: false)]
let both = said.joined(with: more, at: place[0]), kept = both.sheet
check(kept.outdoors == said.outdoors && kept.scan.rooms.contains { $0.name == "Köket" }, "what has been said stays")
// It is seen while one is asked whether the new part lies right, and the new walls are where the home's are.
let asked = both.onPage
check(asked.page.outdoors.map(\.there.name) == ["Balkong"], "the balcony is on the page with the question")
check(!asked.added.isEmpty && asked.added.allSatisfy { piece in
    let middle = (piece.from + piece.to) * 0.5
    return (asked.page.home.blocks.map(\.corners) + asked.page.home.gaps).contains { $0.surrounds(middle) }
}, "and the new pieces lie on its walls")
let file = try! JSONDecoder().decode(SheetPlan.self, from: kept.jsonData())
check(file.scan.walls.count == kept.scan.walls.count && file.outdoors == (ScanParts.glass ? kept.outdoors : []), "and goes in the file")

print(failures == 0 ? "JoinCheck: OK" : "JoinCheck: \(failures) FAILED")
exit(failures == 0 ? 0 : 1)

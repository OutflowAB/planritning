import Foundation

// Checks which floor of a house a scan is, how a walk up the stairs is divided, how the floors are turned to lie as each other, and
// what the queue says of them. It cannot check whether RoomPlan keeps true heights up a staircase: that has to be tried on a phone.
nonisolated(unsafe) var failures = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if !ok {
        failures += 1
        print("  FAILED line \(line): \(what)")
    }
}

// MARK: What the floors are called

var house = House(run: "0123456789ab")
check(house.name(of: 50) == "Entréplan" && house.shownName(of: 50) == nil, "a home with one floor has no name for it")
house.add(51)
check([50, 51].map(house.name) == ["Entréplan", "Övervåning"], "one floor above")
house.add(52)
house.add(49)
check(house.floors.map(\.level) == [49, 50, 51, 52], "the lowest first")
check([49, 50, 51, 52].map(house.name) == ["Källare", "Entréplan", "Plan 2", "Plan 3"], "four floors")
house.rename(51, to: "  Barnens\n våning ")
check(house.name(of: 51) == "Barnens våning", "a name of one's own")
house.rename(51, to: " ")
check(house.name(of: 51) == "Plan 2", "nothing gives back the name that follows from the floors")
house.rename(51, to: String(repeating: "å", count: 50))
check(house.name(of: 51).utf16.count == 40, "no longer than the web takes")
check(house.level(.up, from: 50) == 53 && house.level(.down, from: 51) == 48, "past the floors that are there")
check(House(run: "0123456789ab", floors: [.init(level: 98)]).level(.up, from: 98) == nil, "no more than the web takes")
check(House.newRun().wholeMatch(of: /[0-9a-f]{12}/) != nil, "the house's number is as the web wants it")

var upstairs = House(floors: [.init(level: 50), .init(level: 49)])
check(upstairs.entrance(is: 49) && upstairs.floors.map(\.level) == [50, 51], "began upstairs: the other one is where one comes in")
check(upstairs.name(of: 51) == "Övervåning", "and the first is the upper floor")

// The same level twice never takes the place of anything.
var twice = House(run: "0123456789ab")
let first = twice.take([50], among: [])
let second = twice.take([50, 51], among: first)
check(second.map(\.floor) == ["Entréplan, del 2", "Övervåning"] && second[0].part == 2 && second[1].part == nil, "a level that is there gets a sheet beside it")
check(twice.take([50], among: first + second)[0].part == 3, "and one more")
check(House.all(of: second + [twice.label(of: 50)]).first == twice, "a house is put together from what the queue has")

// MARK: A walk up the stairs in one scan

func levels(_ home: ScannedHome) -> Int { Storeys.split(home).storeys.count }

let both = entranceFloor() + upperFloor()
for degrees in stride(from: -180.0, to: 180, by: 15) {
    let split = Storeys.split(both.held(degrees))
    check(split.storeys.count == 2 && split.began == 0, "two floors, held at \(degrees)")
    check(split.storeys.map(\.walls.count) == [16, 20] && split.storeys.map(\.doors.count) == [5, 4] && split.storeys.map(\.windows.count) == [4, 5], "everything on its floor, held at \(degrees)")
}
let fromAbove = Storeys.split(both.held(20, low: 2.7))
check(fromAbove.storeys.count == 2 && fromAbove.began == 1, "begun upstairs")
let three = Storeys.split((cellar() + entranceFloor() + upperFloor()).held(33))
check(three.storeys.map(\.walls.count) == [8, 16, 20] && three.began == 1, "cellar, entrance and upper floor")
check(levels(entranceFloor() + entranceFloor(2.7)) == 2, "the same plan on both floors")

// Homes with one floor that must never be divided.
var sunken = entranceFloor()
sunken.room(Box(9.5, 0, 4, 5), -0.5, 2.4, doors: [3: 2], name: "livingRoom")
check(levels(sunken) == 1, "two steps down to the living room")
var half = entranceFloor()
half.room(Box(9.5, 0, 4, 5), -1.3, 1.2, doors: [3: 2], name: "livingRoom")
half.room(Box(9.5, 5, 4, 3.5), -1.3, 1.2, doors: [0: 2], name: "bedroom")
let halves = Storeys.split(half)
check(halves.storeys.count == 1 && Set(halves.storeys[0].walls).count == half.walls.count, "half a storey beside the rest lies on the same sheet")
check(halves.doubts.isEmpty || halves.doubts == [.halfLevels], "and nothing else is asked")
var high = entranceFloor()
for index in 12..<16 { high.walls[index].top = 5.1 }
check(levels(high) == 1, "a living room as high as two floors")
var cupboards = entranceFloor()
cupboards.thing("storage", Box(0.1, 0.1, 2, 0.4), 1.5, 2.3)
cupboards.doors += [Upright(from: P(x: 0.2, y: 0), to: P(x: 0.8, y: 0), bottom: 2.1, top: 2.4)]
check(levels(cupboards) == 1, "cupboards high up")
check(levels(.nothing) == 1 && Storeys.split(.nothing, .other).storeys.count == 1, "nothing at all")
var junk = both
junk.walls[3].top = .nan
junk.walls[5].from.x = .infinity
check(levels(junk) == 1, "numbers that are no numbers are left alone")

// What was only seen up the stairs.
for (what, piece) in [
    ("one wall", [Upright(from: P(x: 4, y: 3), to: P(x: 7, y: 3), bottom: 2.7, top: 5.1)]),
    ("a railing", [Upright(from: P(x: 4, y: 3), to: P(x: 7, y: 3), bottom: 2.7, top: 3.6)]),
    ("one wall down the stairs", [Upright(from: P(x: 4, y: 3), to: P(x: 7, y: 3), bottom: -2.6, top: -0.2)]),
] {
    var home = entranceFloor()
    home.walls += piece
    let split = Storeys.split(home)
    check(split.storeys.count == 1 && split.storeys[0].walls == Array(0..<16), "\(what) seen from the hall does not run across it")
}
var well = entranceFloor()
well.walls.append(Upright(from: P(x: 4, y: 3.9), to: P(x: 7, y: 3.9), bottom: -2.6, top: 2.4))
check(Storeys.split(well).storeys[0].walls.count == 17, "a wall of the stairwell that goes through this floor stays")
var landing = entranceFloor()
landing.walls += [Upright(from: P(x: 4, y: 0), to: P(x: 7, y: 0), bottom: 2.7, top: 5.1), Upright(from: P(x: 7, y: 0), to: P(x: 7, y: 4), bottom: 2.7, top: 5.1)]
let seen = Storeys.split(landing)
check(seen.storeys.count == 2 || seen.hasOther, "two walls upstairs can be made a floor of their own")
var bathroom = entranceFloor()
bathroom.room(Box(4, 0, 2, 2.2), 2.7, 5.1, doors: [2: 1], name: "bathroom")
bathroom.thing("toilet", Box(4.2, 0.2, 0.4, 0.6), 2.7, 3.5)
check(levels(bathroom) == 2, "one small room upstairs is a floor")

// A home with twenty rooms on each of two floors.
var large = ScannedHome.nothing
for floor in 0..<2 {
    for room in 0..<20 {
        let box = Box(Double(room % 5) * 3.4, Double(room / 5) * 3.8, 3.3, 3.7), low = Double(floor) * 2.8
        large.room(box, low, low + 2.4, doors: [room % 4: 1], windows: [(room + 1) % 4: 1.6], name: "bedroom")
        large.thing("bed", Box(box.x + 0.5, box.y + 0.5, 1.6, 2), low, low + 0.5)
    }
}
let largeSplit = Storeys.split(large.held(70))
check(largeSplit.storeys.map(\.walls.count) == [80, 80] && largeSplit.storeys.map(\.objects.count) == [20, 20], "twenty rooms on each floor")

// MARK: Which way they lie, scanned one by one

/// Whether the plan lies as the house does: turned a quarter, half or mirrored it does not.
func liesAs(_ home: ScannedHome, _ plan: ScanPlan) -> Bool {
    zip(home.flat.walls, plan.walls).allSatisfy { one, other in
        let (a, b) = (one.end - one.start, other.end - other.start)
        return (a.x * b.x + a.y * b.y) / (a.length * b.length) > 0.95
    }
}
/// The upper floor as it is kept, when the lower one lies along the page in whatever way it was held.
func turned(_ upper: ScanPlan, over lower: ScanPlan) -> (plan: ScanPlan, how: FloorTurn) {
    let how = FloorTurn.find(upper, over: lower)
    return (FloorTurn.quarterTurned(FloorTurn.square(upper), how.quarters), how)
}
var dice = Dice(state: 5)
var tally: [FloorTurn.Sureness: (count: Int, right: Int)] = [:]
for _ in 0..<60 {
    let held = dice.between(-180, 180)
    // Laid along the page by its walls, which way up is as it happens.
    let lower = FloorTurn.square(entranceFloor().noisy(0.02, &dice).held(held).flat)
    let upper = upperFloor().noisy(0.02, &dice).held(dice.between(-180, 180), from: P(x: 5, y: 3.5), low: 2.7).flat
    let (plan, how) = turned(upper, over: lower)
    // The lower one says how the house lies on the page now.
    let quarter = (0..<4).first { liesAs(entranceFloor(), FloorTurn.quarterTurned(lower, $0)) }!
    let isRight = liesAs(upperFloor(), FloorTurn.quarterTurned(plan, quarter))
    tally[how.sureness, default: (0, 0)].count += 1
    if isRight { tally[how.sureness]!.right += 1 }
}
print("  turned: " + tally.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.right) of \($0.value.count)" }.joined(separator: ", "))
check(tally[.sure].map { $0.right == $0.count } ?? true, "a sure one is right")
check((tally[.likely]?.right ?? 0) + (tally[.sure]?.right ?? 0) >= 48, "most are found")

var square = ScannedHome.nothing
square.room(Box(0, 0, 6, 6), 0, 2.4)
check(FloorTurn.find(square.flat, over: square.held(40).flat).sureness == .guess, "a square house can lie any way, and that is said")
let oneWall = ScanPlan(walls: [.init(start: P(x: 0, y: 0), end: P(x: 3, y: 1.7))], doors: [], windows: [], openings: [], rooms: [], objects: [])
let noWall = ScanPlan(walls: [], doors: [], windows: [], openings: [], rooms: [], objects: [])
for upper in [oneWall, noWall] {
    for lower in [oneWall, noWall, entranceFloor().flat] { check(FloorTurn.find(upper, over: lower).sureness == .guess, "a wall or nothing says nothing") }
}
let pressed = (0..<4).reduce(entranceFloor().flat) { plan, _ in FloorTurn.quarterTurned(plan) }
check(liesAs(entranceFloor(), pressed) && !liesAs(entranceFloor(), FloorTurn.quarterTurned(entranceFloor().flat)), "four presses on Vrid is where one began")
let before = entranceFloor().flat, after = FloorTurn.quarterTurned(before)
check(polygonAreaSign(before) == polygonAreaSign(after), "turned and never mirrored")
for degrees in -44...46 {
    let plan = FloorTurn.square(entranceFloor().held(Double(degrees)).flat)
    check(abs(FloorTurn.toThePage(plan.walls.map { ($0.start, $0.end) })) < 1e-6, "the web does not turn it once more, held at \(degrees)")
}

func polygonAreaSign(_ plan: ScanPlan) -> Bool {
    let corners = plan.walls.prefix(4).map(\.start)
    return zip(corners, corners.dropFirst() + corners.prefix(1)).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y } > 0
}

// MARK: Which floor a scan is

/// The levels, and which of them is only a piece of a floor that is here already.
func places(_ home: ScannedHome, asked: Int, _ way: House.Way, _ known: [(level: Int, plan: ScanPlan)]) -> [String] {
    let split = Storeys.split(home)
    let (levels, isAgain) = House.places(of: split.storeys.map(home.plan), began: split.began, known: known, asked: asked, going: way)
    return zip(levels, isAgain).map { "\($0)\($1 ? " again" : "")" }
}
let ground: [(level: Int, plan: ScanPlan)] = [(50, entranceFloor().held(10).flat)]
check(places(upperFloor().held(77, low: 2.7), asked: 51, .up, ground) == ["51"], "gone up and then begun")
check(places((hall() + upperFloor()).held(77), asked: 51, .up, ground) == ["50 again", "51"], "begun at the foot of the stairs: the hall is there already")
check(places((entranceFloor() + upperFloor()).held(77), asked: 51, .up, ground) == ["50", "51"], "all of the entrance floor once more is not thrown away")
check(places((upperFloor() + entranceFloor(5.4)).held(77, low: 2.7), asked: 51, .up, ground) == ["51", "52"], "on up to the attic in the same scan")
check(places((hall() + upperFloor()).held(77, low: 2.7), asked: 51, .up, ground) == ["50 again", "51"], "down the stairs again before Klar")
check(places((cellar() + hall()).held(5), asked: 49, .down, ground) == ["49", "50 again"], "begun at the top of the cellar stairs")
check(places(cellar().held(5, low: -2.4), asked: 49, .down, ground) == ["49"], "down in the cellar")
check(places(hall().held(77), asked: 51, .up, ground) == ["51"], "never went up: it is kept, whatever it looks like")

print(failures == 0 ? "FloorsCheck: OK" : "FloorsCheck: \(failures) FAILED")
exit(failures == 0 ? 0 : 1)

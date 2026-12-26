import Foundation

// Checks how a scan becomes a drawing, without a phone or Xcode:
//   swiftc -swift-version 6 ios/Ritby.swiftpm/{ScanPlan,HomeModel,AddressParts}.swift ios/HomeModelCheck/main.swift -o /tmp/home-check && /tmp/home-check

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition {
        print("FAIL (line \(line)): \(message)")
        exit(1)
    }
}
func near(_ a: Double, _ b: Double, _ tolerance: Double = 0.002) -> Bool { abs(a - b) <= tolerance }

typealias Wall = ScanPlan.Wall
func wall(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ thickness: Double? = 0.2) -> Wall {
    Wall(start: PlanPoint(x: x1, y: y1), end: PlanPoint(x: x2, y: y2), thickness: thickness)
}
func plan(_ walls: [Wall], doors: [ScanPlan.Opening] = [], windows: [ScanPlan.Opening] = [], openings: [ScanPlan.Opening] = []) -> ScanPlan {
    ScanPlan(walls: walls, doors: doors, windows: windows, openings: openings, rooms: [], objects: [])
}
func turned(_ plan: ScanPlan, _ degrees: Double) -> ScanPlan {
    let (c, s) = (cos(degrees * .pi / 180), sin(degrees * .pi / 180))
    func turn(_ p: PlanPoint) -> PlanPoint { PlanPoint(x: p.x * c - p.y * s + 3, y: p.x * s + p.y * c - 1) }
    var plan = plan
    for index in plan.walls.indices {
        plan.walls[index].start = turn(plan.walls[index].start)
        plan.walls[index].end = turn(plan.walls[index].end)
    }
    return plan
}
func area(_ home: HomeModel) -> Double { home.blocks.map { polygonArea($0.corners) }.reduce(0, +) }

/// How far two blocks stand into each other. Not above zero when they only touch.
func overlap(_ a: HomeModel.Block, _ b: HomeModel.Block) -> Double {
    var least = Double.infinity
    for shape in [a.corners, b.corners] {
        for corner in 0..<2 {
            let edge = shape[corner + 1] - shape[corner]
            let axis = edge * (1 / edge.length)
            let (one, other) = (a.corners.map { $0.dot(axis) }, b.corners.map { $0.dot(axis) })
            least = min(least, min(one.max()!, other.max()!) - max(one.min()!, other.min()!))
        }
    }
    return least
}
func standsFree(_ home: HomeModel) -> Bool {
    home.blocks.indices.allSatisfy { a in home.blocks.indices.allSatisfy { b in a >= b || overlap(home.blocks[a], home.blocks[b]) < 0.002 } }
}

// Four walls, measured along their middles as RoomPlan gives them: whole corners, and nothing twice.
let room = plan([wall(0, 0, 5, 0), wall(5, 0, 5, 4), wall(5, 4, 0, 4), wall(0, 4, 0, 0)])
let home = HomeModel(room)
check(home.blocks.count == 4 && standsFree(home), "the walls do not stand in each other")
check(near(area(home), 5.2 * 4.2 - 4.8 * 3.8), "and together they are the whole ring, got \(area(home))")
check(near(home.size.x, 5.2) && near(home.size.y, 4.2), "as large as the outside")

// However the phone was held when the scan began, the plan lies square to the page.
for degrees in [7.0, 17, 31, 44, -12, 90, 133, 180, 271] {
    let home = HomeModel(turned(room, degrees))
    let sides = [home.size.x, home.size.y].sorted()
    check(near(sides[0], 4.2, 0.01) && near(sides[1], 5.2, 0.01), "square to the page from \(degrees)°, got \(sides)")
    check(standsFree(home), "with whole corners from \(degrees)°")
}

// A wall between two rooms stops at the outer walls.
let two = HomeModel(plan(room.walls + [wall(2, 0, 2, 4, 0.1)]))
check(standsFree(two) && near(area(two), area(home) + 0.1 * 3.8), "an inner wall fills what is between")

// Doors, windows and passages.
let holes = HomeModel(plan(
    room.walls,
    doors: [.init(wall: 0, offset: 1, width: 0.9)], windows: [.init(wall: 1, offset: 1, width: 1.2)], openings: [.init(wall: 2, offset: 0.5, width: 1.5)]
))
check(near(area(holes), area(home) - (0.9 + 1.5) * 0.2), "a door and a passage go down to the floor")
check(holes.gaps.count == 2 && holes.blocks.filter(\.isWindow).count == 1, "and a window does not")
let door = holes.doors[0]
check(near(door.hinge.x, 1) && near(door.closed.x, 1.9) && near(door.open.y, -0.9), "the leaf opens to the left of the wall's direction, as on the web")
check(holes.contents == "0 rum, 1 dörr, 1 fönster", "counted in words, got \(holes.contents)")

// From wherever one looks, what is nearer is drawn after what is behind it.
for degrees in stride(from: 0.0, to: 360, by: 15) {
    let sight = PlanPoint(x: cos(degrees * .pi / 180), y: sin(degrees * .pi / 180))
    let order = holes.order(along: sight)
    check(order.sorted() == Array(holes.blocks.indices), "every piece once")
    var place = [Int](repeating: 0, count: order.count)
    for (index, block) in order.enumerated() { place[block] = index }
    for a in holes.blocks.indices {
        for b in holes.blocks.indices where a != b {
            let (one, other) = (holes.blocks[a].corners.map { $0.dot(sight) }, holes.blocks[b].corners.map { $0.dot(sight) })
            // Wholly in front, and in the way.
            let across = PlanPoint(x: -sight.y, y: sight.x)
            let (left, right) = (holes.blocks[a].corners.map { $0.dot(across) }, holes.blocks[b].corners.map { $0.dot(across) })
            let isInTheWay = left.max()! > right.min()! + 0.01 && right.max()! > left.min()! + 0.01
            if one.max()! < other.min()! - 0.001, isInTheWay { check(place[a] > place[b], "\(a) hides \(b) from \(degrees)°") }
        }
    }
}

// What a phone may send without anybody having thought of it.
for odd in [plan([]), plan([wall(1, 1, 1, 1)]), plan([wall(0, 0, 3, 0, nil)]), plan([wall(0, 0, 3, 0), wall(0, 0, 3, 0)]),
            plan([wall(0, 0, 3, 0)], doors: [.init(wall: 7, offset: 0, width: 1), .init(wall: 0, offset: -2, width: 9)])] {
    let home = HomeModel(odd)
    check(home.order(along: PlanPoint(x: 0, y: -1)).count == home.blocks.count, "nothing is left out")
    check(home.size.x.isFinite && home.size.y.isFinite, "and it has a size")
}

// The name of a room, on a page where a metre is 20 points long.
let words = CGSize(width: 40, height: 9)
/// The walls of a room of this width, five metres deep, round the middle of the page.
func sides(_ wide: Double) -> [CGRect] {
    [CGRect(x: -wide * 10 - 3, y: -50, width: 3, height: 100), CGRect(x: wide * 10, y: -50, width: 3, height: 100)]
}
func spot(_ things: [CGRect]) -> (at: CGPoint, scale: CGFloat) { HomeModel.spot(for: words, near: .zero, clearOf: things, metre: 20) }
check(spot(sides(4)).at == .zero && spot(sides(4)).scale == 1, "in the middle of an ordinary room")
let aside = spot(sides(4) + [CGRect(x: -8, y: -8, width: 16, height: 16)])
check(aside.scale == 1 && abs(aside.at.y) >= 12, "past the toilet")
for wide in stride(from: 1.5, through: 2.11, by: 0.1) {
    let (at, scale) = spot(sides(wide)), edge = CGFloat(wide * 10)
    check(scale < 1 && scale >= 0.6 && at.x + 20 * scale <= edge && at.x - 20 * scale >= -edge, "smaller in a room of \(wide) m, and never over its walls")
}
check(spot(sides(1)).at == .zero, "a cupboard keeps its name in the middle")

// The address: the number is what tells one sheet from the next.
func parts(_ address: String) -> [String] { [AddressParts(address).street, AddressParts(address).number] }
check(parts("Ekvägen 12 B") == ["Ekvägen ", "12 B"], "street and number")
check(parts("Ekvägen") == ["Ekvägen", ""] && parts("") == ["", ""], "no number yet")
check(parts("1:a Långgatan 3") == ["1:a Långgatan 3", ""], "a street that begins with a number")
// And what the map answers.
check(AddressParts.found(street: "Ekvägen", number: "12") == "Ekvägen 12", "a whole address")
check(AddressParts.found(street: "Ekvägen", number: nil) == "Ekvägen ", "ready to have the number written after")
check(AddressParts.found(street: "Storhedsvägen", number: "70–80") == "Storhedsvägen ", "a row of numbers is not one")
check(AddressParts.found(street: " ", number: "3") == nil && AddressParts.found(street: nil, number: "3") == nil, "a number alone is no address")

print("OK")

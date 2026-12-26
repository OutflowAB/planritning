import Foundation

// Checks the small plan that grows while one scans: that it is the home and not its mirror image, that the paper lies still, and that
// everything is always on it. No phone, no Xcode: ios/checks.sh LivePlanCheck

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition {
        print("FAIL (line \(line)): \(message)")
        exit(1)
    }
}
func p(_ x: Double, _ y: Double) -> PlanPoint { PlanPoint(x: x, y: y) }
func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> [PlanPoint] { [p(x, y), p(x + width, y), p(x + width, y + height), p(x, y + height)] }
/// Seen from one end to the other, unless something else is said.
func seen(_ a: PlanPoint, _ b: PlanPoint, tellsEdges: Bool = true, ends: Bool = true, isSure: Bool = true, floor: Double = -1.4) -> LiveScan.Surface {
    .init(center: (a + b) * 0.5, direction: b - a, width: (b - a).length, bottom: floor, top: floor + 2.5, hasEnds: ends, hasEdges: tellsEdges, isSure: isSure)
}
func turned(_ point: PlanPoint, _ degrees: Double) -> PlanPoint {
    let angle = degrees * .pi / 180
    return p(point.x * cos(angle) - point.y * sin(angle), point.x * sin(angle) + point.y * cos(angle))
}

// Nothing, one wall, and what is not a wall.
check(LivePlan(LiveScan(), after: nil).walls.isEmpty, "nothing found yet")
var scan = LiveScan()
scan.walls = [seen(p(0, 0), p(4, 0)), seen(p(2, 2), p(2, 2))]
scan.floors = [.init(outline: [p(0, 0), p(1, 0)], height: 0)]
var plan = LivePlan(scan, after: nil, eye: (p(50, 50), 0))
check(plan.walls.count == 1 && plan.floors.isEmpty && plan.frame.holds(p(50, 50)), "a wall without length is none, and whoever stands far away is on the paper")

// The same way round as the finished sheet, however the phone was held: from the long wall to the short one it goes clockwise.
for degrees in stride(from: 0.0, to: 360, by: 15) {
    let corners = [p(0, 0), p(6, 0), p(6, 2)].map { turned($0, degrees) }
    let plan = LivePlan(LiveScan(walls: [seen(corners[0], corners[1]), seen(corners[1], corners[2])]), after: nil)
    let (a, b, c) = (plan.frame.turned(corners[0]), plan.frame.turned(corners[1]), plan.frame.turned(corners[2]))
    check((b - a).cross(c - b) > 0, "never a mirror image: \(degrees)")
    check(min(abs((b - a).x), abs((b - a).y)) < 0.01, "the walls run along the paper: \(degrees)")
}

// The paper lies still while the walls settle, and a wall that is only half seen is thin.
scan = LiveScan(walls: [seen(p(0, 0), p(4, 0.1))])
plan = LivePlan(scan, after: nil, eye: (p(1, 2), 0))
let first = plan.frame
scan.walls = [seen(p(0, 0), p(4, 0.05)), seen(p(4, 0), p(4.02, 3), ends: false)]
plan = LivePlan(scan, after: plan, eye: (p(1, 2), 0))
check(plan.frame == first, "it does not follow every little change")
check(plan.walls.count == 1 && plan.begun.count == 1, "half seen")
// RoomPlan finds that it was wrong by almost six degrees: the paper follows, once.
scan = LiveScan(walls: [seen(p(0, 0), p(4, 0.4)), seen(p(0, 0), p(-0.4, 4))])
var moves = 0
for _ in 0..<6 {
    let before = plan.frame
    plan = LivePlan(scan, after: plan, eye: (p(1, 2), 0))
    if plan.frame != before { moves += 1 }
}
check(moves == 1, "one move and not \(moves)")
// Near 45 degrees two ways of lying are as good as each other. It must not jump between them.
var before: LivePlan?, largest = 0.0
for look in 0..<60 {
    let next = LivePlan(LiveScan(walls: [seen(p(0, 0), turned(p(4, 0), 45 + (look % 2 == 0 ? 0.8 : -0.8)))]), after: before)
    if let before { largest = max(largest, abs(next.frame.turn - before.frame.turn)) }
    before = next
}
check(largest < 0.06, "it turned \(largest) at once")

// The home grows: the paper is made larger a few times and not all the time, and nothing is ever outside it.
var grown: LivePlan?
moves = 0
for look in 1...80 {
    let wide = Double(look) * 0.2, deep = min(wide, 8)
    let scan = LiveScan(walls: [seen(p(0, 0), p(wide, 0)), seen(p(0, 0), p(0, deep))], floors: [.init(outline: box(0, 0, wide, deep), height: -1.4)])
    let next = LivePlan(scan, after: grown, eye: (p(wide, 1), 0))
    if let grown, grown.frame != next.frame { moves += 1 }
    check(next.frame.holds(p(wide, 0)) && next.frame.holds(p(0, deep)), "everything is on the paper at look \(look)")
    grown = next
}
check(moves <= 7, "\(moves) moves")
check(grown!.missing.count == 2, "two sides of the floor have no wall")
// It is asked about afterwards only where that is switched on.
check(grown!.words == "Där det är streckat syns ingen vägg." + (ScanParts.glass ? " Är det glas säger du det efteråt." : ""), "what is said: \(grown!.words ?? "-")")

// RoomPlan does not say which edges it has seen: then it is a matter of how sure it is.
scan = LiveScan(walls: [seen(p(0, 0), p(4, 0), tellsEdges: false, ends: false), seen(p(0, 0), p(0, 4), tellsEdges: false, ends: false, isSure: false)])
plan = LivePlan(scan, after: nil)
check(plan.walls.count == 1 && plan.begun.count == 1, "sure and not sure")

// Up the stairs with the camera on: only the storey one stands on, and never both on each other.
let down = [seen(p(0, 0), p(8, 0)), seen(p(0, 0), p(0, 6))], up = [seen(p(1, 1), p(5, 1), floor: 1.3)]
scan = LiveScan(walls: down + up, floors: [.init(outline: box(0, 0, 8, 6), height: -1.4), .init(outline: box(1, 1, 4, 4), height: 1.3)])
check(LivePlan(scan, after: nil, eye: (p(2, 2), 0)).walls.count == 2, "downstairs")
check(LivePlan(scan, after: nil, eye: (p(2, 2), 2.8)).walls.count == 1, "upstairs")

// Twenty rooms and more. It is made three times a second on a phone that has enough to do.
scan = LiveScan()
for index in 0..<75 {
    let (x, y) = (Double(index % 12) * 3, Double(index / 12) * 3.5)
    scan.walls += [seen(p(x, y), p(x + 3, y)), seen(p(x, y), p(x, y + 3.5), ends: index % 3 > 0)]
    scan.doors.append(seen(p(x + 1, y), p(x + 1.8, y)))
}
scan.floors = [.init(outline: box(0, 0, 36, 24), height: -1.4)]
plan = LivePlan(scan, after: nil)
let time = ContinuousClock().measure { for _ in 0..<50 { plan = LivePlan(scan, after: plan, eye: (p(3, 3), 0)) } } / 50
check(plan.walls.count + plan.begun.count >= 150 && time < .milliseconds(30), "150 walls take \(time)")
print("LivePlanCheck: OK")

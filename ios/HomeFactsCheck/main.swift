import Foundation

// Checks what is said under the plan, and above all when nothing is said: a number that is wrong is worse than none. No phone, no
// Xcode: ios/checks.sh HomeFactsCheck

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition {
        print("FAIL (line \(line)): \(message)")
        exit(1)
    }
}
func p(_ x: Double, _ y: Double) -> PlanPoint { PlanPoint(x: x, y: y) }
func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> [PlanPoint] { [p(x, y), p(x + width, y), p(x + width, y + height), p(x, y + height)] }
func walls(_ corners: [PlanPoint]) -> [ScanPlan.Wall] { corners.indices.map { .init(start: corners[$0], end: corners[($0 + 1) % corners.count]) } }
func plan(_ walls: [ScanPlan.Wall], _ rooms: [PlanPoint] = []) -> ScanPlan {
    ScanPlan(walls: walls, doors: [], windows: [], openings: [], rooms: rooms.map { .init(name: "Rum", center: $0, outline: nil) }, objects: [])
}
func turned(_ point: PlanPoint, _ degrees: Double) -> PlanPoint {
    let angle = degrees * .pi / 180
    return p(point.x * cos(angle) - point.y * sin(angle), point.x * sin(angle) + point.y * cos(angle))
}
func plain(_ words: String?) -> String { words?.replacing("\u{a0}", with: " ") ?? "nil" }

// Nine metres by seven, with a wall across.
let flat = walls(box(0, 0, 9, 7)) + walls(box(0, 0, 4, 7)), floor = box(0, 0, 9, 7)
check(abs(HomeFacts.area(of: [floor], in: plan(flat))! - 63) < 0.01, "63 m²")
for degrees in stride(from: 0.0, to: 360, by: 17) {
    let home = plan(flat.map { .init(start: turned($0.start, degrees), end: turned($0.end, degrees)) })
    check(abs(HomeFacts.area(of: [floor.map { turned($0, degrees) }], in: home)! - 63) < 0.1, "however the phone was held: \(degrees)")
}
check(HomeFacts.area(of: [floor], in: plan(Array(flat.dropFirst())))! > 62.9, "a glass front gives no wall, but the floor is there")
check(abs(HomeFacts.area(of: [box(0, 0, 4, 7), box(4, 0, 5, 7), box(4, 0, 5, 7)], in: plan(flat))! - 63) < 0.1, "a room seen twice is counted once")
// Twenty rooms, each with a floor of its own.
let many = (0..<20).map { box(Double($0 % 5) * 4, Double($0 / 5) * 3, 4, 3) }
check(abs(HomeFacts.area(of: many, in: plan(many.flatMap(walls)))! - 240) < 0.5, "twenty rooms")
check(HomeFacts.area(of: Array(many.dropLast()), in: plan(many.flatMap(walls))) == nil, "one of the twenty has no floor")

// When nothing is said.
check(HomeFacts.area(of: [box(0, 0, 4, 7)], in: plan(flat)) == nil, "the floor of one room of two")
check(HomeFacts.area(of: [box(0, 0, 9, 8.4)], in: plan(flat)) == nil, "a balcony of 12 m² that was seen through the glass")
check(HomeFacts.area(of: [floor], in: plan(flat, [p(12, 3)])) == nil, "a room that was found but has no floor")
check(HomeFacts.area(of: [[p(0, 0), p(9, 7), p(9, 0), p(0, 7)]], in: plan(flat)) == nil, "a floor that crosses itself")
check(HomeFacts.area(of: [], in: plan(flat)) == nil && HomeFacts.area(of: [floor], in: plan([])) == nil, "no floor, or no walls")
check(HomeFacts.area(of: [[p(.nan, 0), p(9, 0), p(9, 7)]], in: plan(flat)) == nil, "what is not a number")

typealias Height = HomeFacts.WallHeight
check(HomeFacts.height(of: [Height(length: 4, height: 2.4), Height(length: 4, height: 2.42), Height(length: 1, height: 1.1)]) == 2.4, "one low piece is no matter")
check(HomeFacts.height(of: [Height(length: 4, height: 2.4), Height(length: 4, height: 2.8)]) == nil, "two ceilings")
check(HomeFacts.height(of: [3.6, 3.6, 1, 2.4, 2].map { Height(length: 5, height: $0) }) == nil, "a sloping ceiling")
check(HomeFacts.height(of: [Height(length: 8, height: 1.2)]) == nil, "the ceiling was never in the picture")
check(HomeFacts.height(of: [Height(length: 1, height: 2.4)]) == nil && HomeFacts.height(of: []) == nil, "too little to go by")

// The rooms are counted as an agent counts them, or not at all.
let home = ["Vardagsrum", "Sovrum", "Sovrum", "Kök", "Hall", "Badrum", "Klk"]
check(plain(HomeFacts(rooms: home, area: 62.3, height: 2.43).words) == "3 rum och kök, ca 62 m², takhöjd 2,4 m", "the whole line")
check(plain(HomeFacts(rooms: ["Sovrum", "Badrum"], area: nil, height: 2.96).words) == "1 rum, takhöjd 3,0 m", "an upper floor, without the area")
check(plain(HomeFacts(rooms: home + ["Rum"], area: 62.3, height: nil).words) == "ca 62 m²", "nobody has said what the last room is")
check(plain(HomeFacts(rooms: ["Kök", "Hall"], area: 20, height: nil).words) == "ca 20 m²", "a part of a home")
check(HomeFacts(rooms: [], area: nil, height: nil).words == nil, "nothing to say")
print("HomeFactsCheck: OK")

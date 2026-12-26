import CoreGraphics
import Foundation

// A scan as something to draw: its walls cut where the doors and windows are, and put together at the
// corners. Plain geometry with no SwiftUI in it, like ScanPlan, so it can be checked on a Mac (see
// ../ScanPlanCheck).

nonisolated struct HomeModel: Equatable {
    /// A piece of wall that stands on the floor. `corners` go round it, seen from above.
    nonisolated struct Block: Equatable {
        var corners: [PlanPoint]
        var height: Double
        var isWindow = false
    }

    nonisolated struct Door: Equatable {
        var hinge: PlanPoint
        /// Where the leaf ends when the door is closed, and when it stands open.
        var closed: PlanPoint
        var open: PlanPoint
    }

    var blocks: [Block]
    var doors: [Door]
    /// Where the wall is cut down to the floor, round the corners as for a block.
    var gaps: [[PlanPoint]]
    var rooms: [ScanPlan.Room]
    var objects: [ScanPlan.Object]
    var floor: [PlanPoint]
    var low: PlanPoint
    var high: PlanPoint
    /// Which block of a pair lies on which side of the line between them. It decides what hides what,
    /// from wherever the home is looked at.
    private(set) var sides: [Side] = []

    nonisolated struct Side: Equatable {
        var here: Int
        var there: Int
        /// From `here` to `there`.
        var across: PlanPoint
    }

    /// The walls are drawn cut off here, so that the rooms can be seen.
    static let wallHeight = 1.0
    static let sillHeight = 0.4
    /// The same as the web app uses when the scanner gave a wall no thickness.
    static let usualThickness = 0.15

    var middle: PlanPoint { (low + high) * 0.5 }
    var size: PlanPoint { high - low }

    init(_ scan: ScanPlan) {
        let plan = scan.squaredToThePage
        let ends = Self.joined(plan.walls)
        var blocks: [Block] = []
        var doors: [Door] = []
        var gaps: [[PlanPoint]] = []
        rooms = plan.rooms
        objects = plan.objects

        for (index, wall) in plan.walls.enumerated() {
            let run = wall.end - wall.start
            let length = run.length
            guard length > 0 else { continue }
            let along = run * (1 / length)
            // To the left of the wall's own direction, which is where the web app lets its doors open.
            let aside = PlanPoint(x: along.y, y: -along.x)
            let half = aside * ((wall.thickness ?? Self.usualThickness) / 2)
            func corners(from: Double, to: Double) -> [PlanPoint] {
                let (a, b) = (wall.start + along * from, wall.start + along * to)
                return [a - half, b - half, b + half, a + half]
            }
            func block(from: Double, to: Double, height: Double, isWindow: Bool = false) {
                guard to - from > 0.005 else { return }
                blocks.append(Block(corners: corners(from: from, to: to), height: height, isWindow: isWindow))
            }

            for door in plan.doors where door.wall == index {
                let hinge = wall.start + along * door.offset
                doors.append(Door(hinge: hinge, closed: hinge + along * door.width, open: hinge + aside * door.width))
            }
            let cuts = (plan.doors + plan.openings).map { ($0, false) } + plan.windows.map { ($0, true) }
            var reached = ends[index].from
            for (cut, isWindow) in cuts.filter({ $0.0.wall == index }).sorted(by: { $0.0.offset < $1.0.offset }) {
                let (from, to) = (max(cut.offset, reached), min(cut.offset + cut.width, ends[index].to))
                guard to > from else { continue }
                block(from: reached, to: from, height: Self.wallHeight)
                if isWindow {
                    block(from: from, to: to, height: Self.sillHeight, isWindow: true)
                } else {
                    gaps.append(corners(from: from, to: to))
                }
                reached = to
            }
            block(from: reached, to: ends[index].to, height: Self.wallHeight)
        }

        self.blocks = blocks
        self.doors = doors
        self.gaps = gaps
        let points = blocks.flatMap(\.corners)
        low = PlanPoint(x: points.map(\.x).min() ?? 0, y: points.map(\.y).min() ?? 0)
        high = PlanPoint(x: points.map(\.x).max() ?? 1, y: points.map(\.y).max() ?? 1)
        floor = plan.floor ?? plan.rooms.compactMap(\.outline).max { polygonArea($0) < polygonArea($1) } ?? []

        for here in blocks.indices {
            for there in blocks.indices where there > here {
                sides.append(Side(here: here, there: there, across: Self.across(blocks[here].corners, blocks[there].corners)))
            }
        }
    }

    /// The blocks from the farthest to the nearest, for someone who looks along `sight`: what comes later
    /// may hide what came before, never the other way round.
    func order(along sight: PlanPoint) -> [Int] {
        var before = Array(repeating: 0, count: blocks.count)
        var after = Array(repeating: [Int](), count: blocks.count)
        // How far each reaches to the sides, as seen from here. Those that do not lie behind one another need no order.
        let aside = PlanPoint(x: -sight.y, y: sight.x)
        let reach = blocks.map { block in
            let places = block.corners.map { $0.dot(aside) }
            return (from: places.min()!, to: places.max()!)
        }
        for side in sides {
            guard reach[side.here].from < reach[side.there].to - 0.001, reach[side.there].from < reach[side.here].to - 0.001 else { continue }
            // The one on the viewer's side of the line cannot be hidden by the one behind it.
            let far = side.across.dot(sight) < 0 ? side.here : side.there
            let near = far == side.here ? side.there : side.here
            after[far].append(near)
            before[near] += 1
        }
        var free = blocks.indices.filter { before[$0] == 0 }
        var order: [Int] = []
        var isDone = Array(repeating: false, count: blocks.count)
        while order.count < blocks.count {
            // Blocks that hide each other in a ring cannot be put in order. Any of them may then go first.
            let next = free.popLast() ?? blocks.indices.first { !isDone[$0] }!
            guard !isDone[next] else { continue }
            isDone[next] = true
            order.append(next)
            for near in after[next] {
                before[near] -= 1
                if before[near] == 0, !isDone[near] { free.append(near) }
            }
        }
        return order
    }

    /// The direction across the widest gap between two blocks, or across the smallest overlap where they meet.
    private static func across(_ here: [PlanPoint], _ there: [PlanPoint]) -> PlanPoint {
        var best = (gap: -Double.infinity, across: PlanPoint(x: 1, y: 0))
        for shape in [here, there] {
            for corner in 0..<2 {
                let edge = shape[corner + 1] - shape[corner]
                guard edge.length > 0 else { continue }
                let axis = edge * (1 / edge.length)
                let (a, b) = (here.map { $0.dot(axis) }, there.map { $0.dot(axis) })
                let (forward, back) = (b.min()! - a.max()!, a.min()! - b.max()!)
                if forward > best.gap { best = (forward, axis) }
                if back > best.gap { best = (back, axis * -1) }
            }
        }
        return best.across
    }

    /// Where every wall begins and ends when the corners have been put together: the thicker of two walls that
    /// meet goes on to the outside of the other, which stops at it. That way no two pieces stand in each other.
    private static func joined(_ walls: [ScanPlan.Wall]) -> [(from: Double, to: Double)] {
        func thick(_ index: Int) -> Double { walls[index].thickness ?? usualThickness }
        func isFirst(_ one: Int, _ other: Int) -> Bool { (thick(one), -one) > (thick(other), -other) }

        return walls.indices.map { index in
            let wall = walls[index]
            let run = wall.end - wall.start
            let length = run.length
            guard length > 0 else { return (0, 0) }
            let along = run * (1 / length)

            /// How much longer the wall is at this end, or shorter.
            func change(at end: PlanPoint) -> Double {
                var change: Double?
                for other in walls.indices where other != index {
                    let there = walls[other].end - walls[other].start
                    guard there.length > 0 else { continue }
                    let axis = there * (1 / there.length)
                    // Two walls in a row go on in each other as they are.
                    guard abs(axis.dot(along)) < 0.7 else { continue }
                    let reach = (thick(index) + thick(other)) / 2 + 0.05
                    let place = (end - walls[other].start).dot(axis)
                    let distance = abs((end - walls[other].start).dot(PlanPoint(x: -axis.y, y: axis.x)))
                    guard distance <= reach, place > -reach, place < there.length + reach else { continue }
                    let isCorner = place < reach || place > there.length - reach
                    // From the end to the middle of the other wall, and then to one of its sides.
                    let toMiddle = -(end - walls[other].start).dot(PlanPoint(x: -axis.y, y: axis.x))
                        / (along.dot(PlanPoint(x: -axis.y, y: axis.x)) * (end == wall.end ? 1 : -1))
                    let amount = toMiddle + (isCorner && isFirst(index, other) ? thick(other) / 2 : -thick(other) / 2)
                    change = max(change ?? -.infinity, amount)
                }
                return change ?? 0
            }
            return (-change(at: wall.start), length + change(at: wall.end))
        }
    }
}

extension HomeModel {
    /// "6 rum, 5 dörrar, 6 fönster".
    nonisolated var contents: String {
        func many(_ count: Int, _ one: String, _ more: String) -> String { "\(count) \(count == 1 ? one : more)" }
        return [
            many(rooms.count, "rum", "rum"),
            many(doors.count, "dörr", "dörrar"),
            many(blocks.count { $0.isWindow }, "fönster", "fönster"),
        ].joined(separator: ", ")
    }
}

extension ScanPlan {
    /// Turned so that the walls run along the page. RoomPlan's axes follow how the phone was held when the scan
    /// began, and the web app turns the plan the same way (`alignToWalls` in lib/floorplan/scan-import.ts).
    nonisolated var squaredToThePage: ScanPlan {
        var (cos, sin) = (0.0, 0.0)
        for wall in walls {
            let run = wall.end - wall.start
            let angle = atan2(run.y, run.x)
            cos += run.length * Foundation.cos(4 * angle)
            sin += run.length * Foundation.sin(4 * angle)
        }
        let turn = -atan2(sin, cos) / 4
        let (c, s) = (Foundation.cos(turn), Foundation.sin(turn))
        func turned(_ point: PlanPoint) -> PlanPoint { PlanPoint(x: point.x * c - point.y * s, y: point.x * s + point.y * c) }

        var plan = self
        for index in walls.indices {
            plan.walls[index].start = turned(walls[index].start)
            plan.walls[index].end = turned(walls[index].end)
            plan.walls[index].straighten()
        }
        for index in rooms.indices {
            plan.rooms[index].center = turned(rooms[index].center)
            plan.rooms[index].outline = rooms[index].outline?.map(turned)
        }
        for index in objects.indices {
            plan.objects[index].center = turned(objects[index].center)
            plan.objects[index].rotation += turn * 180 / .pi
        }
        plan.floor = floor?.map(turned)
        return plan
    }
}

private extension ScanPlan.Wall {
    /// Within a few degrees of straight is made exactly straight.
    nonisolated mutating func straighten() {
        let run = end - start
        let limit = tan(5 * Double.pi / 180)
        if abs(run.y) < abs(run.x) * limit {
            let y = (start.y + end.y) / 2
            (start.y, end.y) = (y, y)
        } else if abs(run.x) < abs(run.y) * limit {
            let x = (start.x + end.x) / 2
            (start.x, end.x) = (x, x)
        }
    }
}

// MARK: - The names of the rooms

extension HomeModel {
    /// Where a name of this size can stand near the middle of its room without touching anything, and how much smaller it has to be
    /// written there. `metre` is how long one is on the page.
    nonisolated static func spot(for size: CGSize, near middle: CGPoint, clearOf things: [CGRect], metre: CGFloat) -> (at: CGPoint, scale: CGFloat) {
        for scale: CGFloat in [1, 0.85, 0.7, 0.6] {
            let (wide, high) = (size.width * scale + 3, size.height * scale)
            let written = CGRect(x: -wide / 2, y: -high / 2, width: wide, height: high)
            for step in steps {
                let spot = CGPoint(x: middle.x + step.x * metre, y: middle.y + step.y * metre)
                let words = written.offsetBy(dx: spot.x, dy: spot.y)
                if !things.contains(where: { $0.intersects(words) }) { return (spot, scale) }
            }
        }
        return (middle, 1)
    }

    /// Where it may move to, in metres and the nearest first.
    private nonisolated static let steps: [CGPoint] = stride(from: CGFloat(-0.8), through: 0.8, by: 0.2)
        .flatMap { x in stride(from: CGFloat(-0.8), through: 0.8, by: 0.2).map { CGPoint(x: x, y: $0) } }
        .sorted { hypot($0.x, $0.y) < hypot($1.x, $1.y) }
}

import Foundation

/// Which way an upper floor lies over the one below when each has been scanned by itself. RoomPlan's directions follow how the
/// phone was held when a scan began, so nothing in the two scans says it outright. The outer walls and the stairs do, as far as
/// they are not alike from two sides, and how sure they are is part of the answer.
///
/// The web turns every plan to its walls by the smallest angle (`alignToWalls` in lib/floorplan/scan-import.ts). A plan whose
/// walls already run along the page therefore stays as it is, so the turn is made here and is kept.
nonisolated struct FloorTurn: Equatable {
    nonisolated enum Sureness: Int, Comparable {
        /// Two ways fit about as well. The person has to look, and the page should show "Vrid".
        case guess
        /// One way fits better, and in one case of ten or so it is another.
        case likely
        case sure

        static func < (one: Sureness, other: Sureness) -> Bool { one.rawValue < other.rawValue }
    }

    /// Quarter turns clockwise, 0 to 3, after the plan's walls have been laid along the page.
    var quarters: Int
    var sureness: Sureness

    // MARK: Turning a plan

    /// Degrees that make these walls run along the page, -45 to 45. The same sum as in the web's `alignToWalls`.
    static func toThePage(_ walls: [(from: PlanPoint, to: PlanPoint)]) -> Double {
        var (cos, sin) = (0.0, 0.0)
        // One odd number would otherwise make the whole plan into nothing.
        for wall in walls where wall.from.isMeasured && wall.to.isMeasured {
            let run = wall.to - wall.from
            let angle = atan2(run.y, run.x)
            cos += run.length * Foundation.cos(4 * angle)
            sin += run.length * Foundation.sin(4 * angle)
        }
        return -atan2(sin, cos) / 4 * 180 / .pi
    }

    /// Laid along the page and nothing else: no wall is straightened, for the web does that. Every floor of a house should be
    /// sent like this, also the first. Sent as it was scanned, a home at nearly 45 degrees could be turned one way here and the
    /// other way on the web.
    static func square(_ plan: ScanPlan) -> ScanPlan { turned(plan, by: toThePage(plan.walls.map { ($0.start, $0.end) })) }

    /// "Vrid": a quarter turn clockwise for each press.
    static func quarterTurned(_ plan: ScanPlan, _ times: Int = 1) -> ScanPlan {
        switch ((times % 4) + 4) % 4 {
        case 1: moved(plan, 90) { PlanPoint(x: -$0.y, y: $0.x) }
        case 2: moved(plan, 180) { PlanPoint(x: -$0.x, y: -$0.y) }
        case 3: moved(plan, 270) { PlanPoint(x: $0.y, y: -$0.x) }
        default: plan
        }
    }

    /// Clockwise on the page, round the place where the scan began.
    static func turned(_ plan: ScanPlan, by degrees: Double) -> ScanPlan { moved(plan, degrees, turning(by: degrees)) }

    static func turned(_ points: [PlanPoint], by degrees: Double) -> [PlanPoint] { points.map(turning(by: degrees)) }

    private static func turning(by degrees: Double) -> (PlanPoint) -> PlanPoint {
        let (cos, sin) = (cos(degrees * .pi / 180), sin(degrees * .pi / 180))
        return { PlanPoint(x: $0.x * cos - $0.y * sin, y: $0.x * sin + $0.y * cos) }
    }

    private static func moved(_ plan: ScanPlan, _ degrees: Double, _ move: (PlanPoint) -> PlanPoint) -> ScanPlan {
        var plan = plan
        for index in plan.walls.indices {
            plan.walls[index].start = move(plan.walls[index].start)
            plan.walls[index].end = move(plan.walls[index].end)
        }
        for index in plan.rooms.indices {
            plan.rooms[index].center = move(plan.rooms[index].center)
            plan.rooms[index].outline = plan.rooms[index].outline?.map(move)
        }
        for index in plan.objects.indices {
            plan.objects[index].center = move(plan.objects[index].center)
            plan.objects[index].rotation = (plan.objects[index].rotation + degrees).remainder(dividingBy: 360)
        }
        plan.floor = plan.floor?.map(move)
        return plan
    }

    // MARK: Finding it

    nonisolated enum Limits {
        /// Metres. Outer walls are 0.1 to 0.3 thinner upstairs in some houses, and the scan adds a few centimetres.
        static let sameWall = 0.35, sameInnerWall = 0.2
        /// Metres. How far apart the same stairs may seem to be, for from above one sees only the upper part.
        static let sameStairs = 0.8
        /// Metres from the stairs that one has gone when the scan is started. A guess: "Starta när du är framme."
        static let startsNear = 2.0
        /// Fewer than this say nothing about which way a floor lies.
        static let leastWalls = 3

        // What each sign is worth, see `LyingPlan.worth`. Fitted on 1,250 made-up houses, so that the four ways' worths give the
        // chance of each of them. `start` got 3.4 there and is set lower, for it rests on what people do.
        static let outer = 5.3, inside = 9.0, inner = 2.4, windows = 2.8, stairs = 8.0, start = 2.0
        /// The part of the walls that stands where the known floor has walls. Of 2,000 made-up floors scanned again 98 % came over
        /// it, and of whole upper floors 0.6 %. Of two or three rooms from an upper floor 14 % did.
        static let sameFloor = 0.85
        /// How likely the best way must be. Of 12,000 other made-up houses 99.8 % of the sure ones and 90 % of the likely ones
        /// were right. No real house was sure without its stairs.
        static let sure = 0.985, likely = 0.75
    }

    /// Works for a cellar as well, with the floor that is known as `lower`. Takes a few hundredths of a second, so keep it off the
    /// main thread.
    static func find(_ upper: ScanPlan, over lower: ScanPlan) -> FloorTurn {
        let (over, under) = (square(upper), square(lower))
        let below = LyingPlan(under)
        let ways = (0..<4).map { quarters in
            (quarters: quarters, best: LyingPlan(quarterTurned(over, quarters)).place(over: below))
        }.sorted { $0.best.worth > $1.best.worth }

        func chance(_ worth: (LyingPlan.Match) -> Double) -> Double {
            1 / ways.reduce(0) { $0 + exp(worth($1.best) - worth(ways[0].best)) }
        }
        // That people start by the stairs is a guess, so it may tip the scale but never make the answer sure.
        // Two walls lie on two walls whichever way they are turned.
        let isEnough = min(upper.walls.count, lower.walls.count) >= Limits.leastWalls
        let sureness: Sureness = !isEnough ? .guess : chance { $0.worth - $0.start * Limits.start } >= Limits.sure ? .sure : chance(\.worth) >= Limits.likely ? .likely : .guess
        return FloorTurn(quarters: ways[0].quarters, sureness: sureness)
    }

    /// For all the floors of one walk, by the two that lie nearest each other. Nil when there is nothing to compare with.
    static func find(_ new: [(level: Int, plan: ScanPlan)], beside known: [(level: Int, plan: ScanPlan)]) -> FloorTurn? {
        new.flatMap { new in known.map { (new, $0) } }.min { abs($0.0.level - $0.1.level) < abs($1.0.level - $1.1.level) }
            .map { find($0.plan, over: $1.plan) }
    }

    /// Whether a scan shows a floor that is there already, all of it or a part. For a scan that was started before the stairs,
    /// and for somebody who scans the same floor twice. Another floor of the same house has the same outer walls, but not the
    /// same rooms. Something to ask about and never to act on, above all when only a few rooms were scanned.
    static func isSameFloor(_ scan: ScanPlan, as known: ScanPlan) -> Bool {
        let (over, below) = (square(scan), LyingPlan(square(known)))
        return (0..<4).contains { LyingPlan(quarterTurned(over, $0)).likeness(to: below) >= Limits.sameFloor }
    }
}

nonisolated extension House {
    /// Which floor each plan of a walk is, and whether it looks like a piece of a floor that is here already. Somebody who starts the
    /// scan at the foot of the stairs, and not when they are up, has a piece of the hall with them. It is something to say and never to
    /// act on: a small floor may look like a part of the one below it, and a piece of the hall may have a room that nobody had opened.
    static func places(
        of plans: [ScanPlan], began: Int, known: [(level: Int, plan: ScanPlan)], asked: Int, going way: Way?
    ) -> (levels: [Int], isAgain: [Bool]) {
        func isKnown(_ plan: ScanPlan, _ level: Int) -> Bool { known.contains { $0.level == level && FloorTurn.isSameFloor(plan, as: $0.plan) } }
        func length(_ plan: ScanPlan) -> Double { plan.walls.reduce(0) { $0 + ($1.end - $1.start).length } }
        var levels = levels(of: plans.count, began: began, at: asked)
        if let way, let early = self.levels(of: plans.count, began: began, startedTooEarlyFor: asked, going: way), zip(plans, early).contains(where: isKnown) {
            levels = early
        }
        let isAgain = zip(plans, levels).map { plan, level in
            known.contains { $0.level == level && length(plan) < length($0.plan) / 2 } && isKnown(plan, level)
        }
        // Never all of it: something was scanned.
        return (levels, isAgain.contains(false) ? isAgain : isAgain.map { _ in false })
    }
}

/// What there is to compare in a plan that lies along the page.
nonisolated struct LyingPlan {
    /// A piece of wall that runs along the page or down it.
    nonisolated struct Line {
        var isLevel: Bool
        /// Its place across, and where along the page it goes from and to.
        var at: Double
        var from: Double
        var to: Double
        /// Which way is out: up or left -1, down or right 1. 0 for a wall with rooms on both sides.
        var out: Int
        var length: Double { to - from }
    }

    nonisolated struct Stairs {
        var center: PlanPoint
        var half: PlanPoint
    }

    nonisolated struct Match {
        var worth: Double
        var shift: PlanPoint
        /// How near the stairs the scan would have begun, 0 to 1.
        var start: Double
    }

    var lines: [Line] = []
    var windows: [Line] = []
    var stairs: [Stairs] = []
    private var walls: [(from: PlanPoint, to: PlanPoint)]
    private var cover: FloorCover
    /// Some points inside, evenly.
    private var inside: [PlanPoint]

    init(_ plan: ScanPlan) {
        let walls = plan.walls.filter { $0.start.isMeasured && $0.end.isMeasured }.map { (from: $0.start, to: $0.end) }
        self.walls = walls
        let cover = FloorCover(FloorCover.Place(around: walls.flatMap { [$0.from, $0.to] }), walls: walls, floors: [])
        self.cover = cover
        let all = cover.squares.indices.filter { cover.squares[$0] }.map(cover.place.middle)
        inside = all.enumerated().filter { $0.offset % max(all.count / 200, 1) == 0 }.map(\.element)

        func pieces(_ from: PlanPoint, _ to: PlanPoint, longest: Double) -> [Line] {
            let run = to - from, isLevel = abs(run.y) < abs(run.x) * 0.15
            guard isLevel || abs(run.x) < abs(run.y) * 0.15 else { return [] }
            let at = isLevel ? (from.y + to.y) / 2 : (from.x + to.x) / 2
            let (a, b) = isLevel ? (min(from.x, to.x), max(from.x, to.x)) : (min(from.y, to.y), max(from.y, to.y))
            let count = max(Int((b - a) / longest), 1), step = (b - a) / Double(count)
            return (0..<count).map { Line(isLevel: isLevel, at: at, from: a + step * Double($0), to: a + step * Double($0 + 1), out: 0) }
        }
        func outward(_ line: Line) -> Int {
            func isIn(_ side: Double) -> Bool {
                let middle = (line.from + line.to) / 2, beside = line.at + side * 0.6
                return FloorCover.isShutIn(line.isLevel ? PlanPoint(x: middle, y: beside) : PlanPoint(x: beside, y: middle), by: walls)
            }
            let (before, after) = (isIn(-1), isIn(1))
            return before == after ? 0 : before ? 1 : -1
        }
        for wall in walls {
            for var piece in pieces(wall.from, wall.to, longest: 0.8) where piece.length > 0.2 {
                piece.out = outward(piece)
                // The next piece of the same wall goes on in the one before.
                if let last = lines.last, last.isLevel == piece.isLevel, last.out == piece.out, last.at == piece.at, abs(last.to - piece.from) < 0.001 {
                    lines[lines.count - 1].to = piece.to
                } else {
                    lines.append(piece)
                }
            }
        }
        for window in plan.windows where plan.walls.indices.contains(window.wall) {
            let wall = plan.walls[window.wall], run = wall.end - wall.start
            guard run.length > 0, wall.start.isMeasured, wall.end.isMeasured, window.offset.isMeasured, window.width.isMeasured else { continue }
            let along = run * (1 / run.length)
            for var piece in pieces(wall.start + along * window.offset, wall.start + along * (window.offset + window.width), longest: .infinity) {
                piece.out = outward(piece)
                if piece.out != 0 { windows.append(piece) }
            }
        }
        for object in plan.objects where object.category == "stairs" && object.center.isMeasured && object.width.isMeasured && object.depth.isMeasured {
            let angle = object.rotation * .pi / 180
            let (c, s) = (abs(cos(angle)), abs(sin(angle)))
            stairs.append(Stairs(center: object.center, half: PlanPoint(x: (object.width * c + object.depth * s) / 2, y: (object.width * s + object.depth * c) / 2)))
        }
    }

    /// The place over another floor where the most fits.
    func place(over below: LyingPlan) -> Match {
        // Every place that lays one outer wall on another, across and down, and stairs on stairs.
        func steps(_ isLevel: Bool) -> [Double] {
            var votes: [Int: Double] = [:]
            for one in lines where one.isLevel == isLevel && one.out != 0 {
                for other in below.lines where other.isLevel == isLevel && other.out == one.out {
                    let place = Int(((other.at - one.at) / 0.1).rounded())
                    for (near, part) in [(-1, 0.5), (0, 1), (1, 0.5)] { votes[place + near, default: 0] += part * min(one.length, other.length) }
                }
            }
            return votes.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(14).map { Double($0.key) * 0.1 }
        }
        var places = steps(false).flatMap { x in steps(true).map { PlanPoint(x: x, y: $0) } }
        for one in stairs { for other in below.stairs { places.append(other.center - one.center) } }
        // Without one straight wall in common: middle on middle.
        if places.isEmpty { places = [below.middle - middle] }
        return places.map { worth(at: $0, over: below) }.max { $0.worth < $1.worth }!
    }

    /// The part of the walls that has a wall in the same place, where the most does.
    func likeness(to other: LyingPlan) -> Double {
        func steps(_ isLevel: Bool) -> [Double] {
            var votes: [Int: Double] = [:]
            for one in lines where one.isLevel == isLevel {
                for other in other.lines where other.isLevel == isLevel {
                    let place = Int(((other.at - one.at) / 0.1).rounded())
                    for (near, part) in [(-1, 0.5), (0, 1), (1, 0.5)] { votes[place + near, default: 0] += part * min(one.length, other.length) }
                }
            }
            return votes.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(20).map { Double($0.key) * 0.1 }
        }
        let (across, down) = (steps(false), steps(true))
        let all = lines.map { line in var line = line; line.out = 0; return line }, others = other.lines.map { line in var line = line; line.out = 0; return line }
        return across.flatMap { x in down.map { Self.part(of: all, movedBy: PlanPoint(x: x, y: $0), on: others, within: 0.25) } }.max() ?? 0
    }

    private var middle: PlanPoint {
        inside.isEmpty ? PlanPoint(x: 0, y: 0) : inside.reduce(PlanPoint(x: 0, y: 0), +) * (1 / Double(inside.count))
    }

    /// The part of some lines that lies on others. What lies a little beside counts for less.
    private static func part(of lines: [Line], movedBy shift: PlanPoint, on others: [Line], within reach: Double) -> Double {
        let length = lines.reduce(0) { $0 + $1.length }
        guard length > 0 else { return 0 }
        let sum = lines.reduce(0.0) { sum, line in
            let (at, along) = line.isLevel ? (line.at + shift.y, shift.x) : (line.at + shift.x, shift.y)
            var on = 0.0
            for other in others where other.isLevel == line.isLevel && other.out == line.out {
                let off = abs(other.at - at)
                guard off < reach else { continue }
                on += max(min(line.to + along, other.to) - max(line.from + along, other.from), 0) * (1 - off / reach / 2)
            }
            return sum + min(on, line.length)
        }
        return sum / length
    }

    func worth(at shift: PlanPoint, over below: LyingPlan) -> Match {
        func part(of lines: [Line], on others: [Line], within reach: Double) -> Double { Self.part(of: lines, movedBy: shift, on: others, within: reach) }
        let outer = part(of: lines.filter { $0.out != 0 }, on: below.lines, within: FloorTurn.Limits.sameWall)
        let inner = part(of: lines.filter { $0.out == 0 }, on: below.lines, within: FloorTurn.Limits.sameInnerWall)
        let window = part(of: windows, on: below.windows, within: FloorTurn.Limits.sameWall)

        // Upper floors seldom go outside the one below, and a floor that covers it all fits better than one in its corner.
        let over = inside.isEmpty ? 0 : Double(inside.count { below.cover.covers($0 + shift) }) / Double(inside.count)
        let shared = over * cover.area
        let all = cover.area + below.cover.area - shared
        let within = all > 0 ? (over + shared / all) / 2 : 0

        var stair = 0.0
        for one in stairs {
            for other in below.stairs {
                let away = (one.center + shift - other.center).length / FloorTurn.Limits.sameStairs
                let isAlong = (one.half.x > one.half.y) == (other.half.x > other.half.y)
                let isLong = max(one.half.x, one.half.y) > 1.4 * min(one.half.x, one.half.y) && max(other.half.x, other.half.y) > 1.4 * min(other.half.x, other.half.y)
                stair = max(stair, exp(-away * away) * (isAlong || !isLong ? 1 : 0.4))
            }
        }
        // The scan begins where the phone was, and that is where the stairs come up.
        var start = 0.0
        for other in below.stairs {
            let x = max(abs(shift.x - other.center.x) - other.half.x, 0), y = max(abs(shift.y - other.center.y) - other.half.y, 0)
            let away = PlanPoint(x: x, y: y).length / FloorTurn.Limits.startsNear
            start = max(start, exp(-away * away))
        }
        typealias Worth = FloorTurn.Limits
        let worth = Worth.outer * outer + Worth.inside * within + Worth.inner * inner + Worth.windows * window + Worth.stairs * stair + Worth.start * start
        return Match(worth: worth, shift: shift, start: start)
    }
}

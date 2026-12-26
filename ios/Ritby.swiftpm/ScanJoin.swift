import Foundation

// "Ett rum till": finds where a second scan belongs on the first, when the person began in a room that is already in.
// Every scan has a middle and a direction of its own, so the only thing the two have in common is that room: its walls,
// doors, windows and what stands in it. Plain geometry on ScanPlan with no RoomPlan in it, so it can be checked on a Mac.
// The joining itself is in ScanJoinMerge.swift.
//
// A place is judged by itself first: how much agrees, and how much speaks against it. It is sure only when no other place
// would have been believed on its own. In a home with two equal rooms both are therefore given, and neither is sure.

nonisolated enum ScanJoin {
    /// Every number one may want to change. "Trials" are the made-up homes in the check on the Mac, not real scans.
    nonisolated enum Limits {
        // MARK: How well two scans of the same wall agree

        /// How far apart, in metres, the same wall may lie in two scans. RoomPlan is good to 2 to 5 cm. The rest is a scale a few per cent off.
        static let wallNoise = 0.06
        /// The same door in Apple's sample home, seen from two rooms, lies 6 to 19 cm apart.
        static let openingNoise = 0.12
        /// Farther apart than this, along the wall, they are two doors.
        static let openingReach = 0.4
        /// Closer than this two walls that run the same way are one: 30 cm is a thick wall and narrower than any room.
        static let sameWall = 0.3
        /// Walls this many degrees apart still run the same way. A short wall in a scan can be a few degrees off.
        static let sameDirection = 10.0
        /// How much the scale of one scan is believed to differ from another's, as a share. LiDAR is about 1 % off.
        static let scaleNoise = 0.01
        /// More than this is not the same home.
        static let mostScale = 0.04

        // MARK: What a match is worth. About the logarithm of how unlikely it is by chance.

        /// A wall in the right place: a room is some metres wide and the wall is hit to within 15 cm.
        static let wallWorth = 2.2
        /// A door or window in the right place in the right wall.
        static let openingWorth = 2.4
        /// A bed or a stove in the right place. They are found less surely than walls.
        static let thingWorth = 1.0
        /// More than a whole room with a door and a window is worth no more: equal rooms in a row agree about all of it as well.
        static let mostWorth = 16.0
        /// A wall that ought to be there and is not. RoomPlan does miss walls, so it does not settle the matter alone.
        static let wallMissing = 3.0
        /// The most that new walls inside a closed part of the first scan, where nobody may have been, can speak against a place.
        static let mostDoubt = 1.5
        static let doorMissing = 1.7
        static let windowMissing = 1.8
        /// A doorless opening is the least sure of what RoomPlan finds.
        static let openingMissing = 0.8
        static let thingMissing = 0.5
        /// The person scans to add something, so a place where everything is there already is less likely.
        static let nothingNew = 3.0

        // MARK: When it is believed

        /// Square metres that both scans must have seen. The smallest toilet is a little over one.
        static let leastShared = 1.0
        /// Square metres that only the second scan has, for it to have added anything. A small closet is about half a one, a little in from its walls.
        static let leastNew = 0.4
        /// To be sure the new part must also be this large beside the shared one. Otherwise it may be a room like one that is in, laid on it.
        static let shareNew = 0.1
        /// How much more must agree than speak against for a place to be shown at all. From the trials with a wrong home.
        static let leastToShow = 6.0
        /// What a place must reach to be sure. From the trials where the room one began in was not in.
        static let leastToBeSure = 11.0
        /// How far ahead of every other place it must be to be sure. From the trials with equal and mirrored rooms.
        static let leastAhead = 6.0
        /// How many places "Prova ett annat läge" can go through.
        static let mostPlaces = 5
        /// Two places closer than this, in metres, are the same one.
        static let samePlace = 0.6
    }

    /// Where the second scan lies on the first.
    nonisolated struct Place: Codable, Equatable {
        /// In radians, the way a point is turned on the plan.
        var turn: Double
        var shift: PlanPoint
        /// 1.02 means that the second scan was 2 % too small beside the first.
        var scale: Double
        /// 0 to 1: how likely this is the right one of all the places, and of none of them.
        var sureness: Double
        /// Square metres that both have seen, and that only the second has.
        var sharedArea: Double
        var newArea: Double

        /// A point in the second scan, where it lies on the first.
        func onFirst(_ point: PlanPoint) -> PlanPoint {
            let (c, s) = (cos(turn) * scale, sin(turn) * scale)
            return PlanPoint(x: point.x * c - point.y * s + shift.x, y: point.x * s + point.y * c + shift.y)
        }
    }

    nonisolated struct Answer: Equatable {
        /// The best first. Empty when the second scan does not fit anywhere.
        var places: [Place]
        /// Nothing but the first place is believable. It is still a guess, so the person is asked all the same.
        var isSure: Bool
        var fits: Bool { !places.isEmpty }
    }

    /// Where the second scan belongs on the first. Takes some hundredths of a second for a large home, so call it off the main thread.
    /// `floors` is what the first scan has seen when it is itself joined from several.
    static func find(_ second: ScanPlan, on first: ScanPlan, floors: [[PlanPoint]]? = nil) -> Answer {
        answer(from: judge(second, on: first, floors: floors))
    }

    static func answer(from judged: [Judged]) -> Answer {
        guard let best = judged.first, best.worth >= Limits.leastToShow else { return Answer(places: [], isSure: false) }
        // How likely each is, with "none of them" as one more. A place as good as the limit is as likely as none.
        let none = exp(Limits.leastToShow - best.worth)
        let all = judged.reduce(none) { $0 + exp($1.worth - best.worth) }
        let shown = judged.prefix(Limits.mostPlaces).filter { $0.worth >= Limits.leastToShow }
        let ahead = judged.count > 1 ? best.worth - judged[1].worth : .infinity
        return Answer(
            places: shown.map { found in
                var place = found.place
                place.sureness = exp(found.worth - best.worth) / all
                return place
            },
            isSure: best.worth >= Limits.leastToBeSure && ahead >= Limits.leastAhead
                && best.place.newArea >= max(Limits.leastShared, Limits.shareNew * best.place.sharedArea)
        )
    }

    /// A place and what it is worth.
    nonisolated struct Judged {
        var place: Place
        var worth: Double
        var agrees: Double
        var against: Double
        /// How many doors and windows fell on each other.
        var openings: Int
    }

    /// All the places that are different from each other, the best first. For the check on the Mac: the app uses `find`.
    static func judge(_ second: ScanPlan, on first: ScanPlan, floors: [[PlanPoint]]? = nil) -> [Judged] {
        let here = Shape(first, floors: floors ?? first.floor.map { [$0] } ?? [])
        let there = Shape(second, floors: second.floor.map { [$0] } ?? [])
        guard here.lines.count > 2, there.lines.count > 2 else { return [] }

        var found: [(fit: Fit, judged: Judged)] = []
        for start in starts(there, on: here) {
            let fit = settled(start, there, on: here)
            // Most of them end up in the same few places.
            guard !found.contains(where: { there.isSame($0.fit, fit, within: 0.03) }) else { continue }
            guard let judged = judged(fit, there, on: here) else { continue }
            if let same = found.firstIndex(where: { there.isSame($0.fit, fit, within: Limits.samePlace) }) {
                if found[same].judged.worth < judged.worth { found[same] = (fit, judged) }
            } else {
                found.append((fit, judged))
            }
        }
        return found.map(\.judged).sorted { $0.worth > $1.worth }
    }
}

// MARK: - A scan made ready to be compared

private typealias Limits = ScanJoin.Limits

/// How the second scan's own plane is laid on the first's.
private nonisolated struct Fit {
    var turn: Double
    var scale = 1.0
    var shift: PlanPoint

    func callAsFunction(_ point: PlanPoint) -> PlanPoint {
        let (c, s) = (cos(turn) * scale, sin(turn) * scale)
        return PlanPoint(x: point.x * c - point.y * s + shift.x, y: point.x * s + point.y * c + shift.y)
    }

    var back: Fit {
        var back = Fit(turn: -turn, scale: 1 / scale, shift: PlanPoint(x: 0, y: 0))
        back.shift = back(shift) * -1
        return back
    }
}

/// A scan turned so that most walls run along x or y, with its middle in the middle.
private nonisolated struct Shape {
    nonisolated struct Line {
        var start, end, along: PlanPoint
        var length: Double
        /// From 0 up to pi: which way a wall is drawn says nothing.
        var angle: Double
        /// Straight out to one side of the wall.
        var aside: PlanPoint { PlanPoint(x: -along.y, y: along.x) }
    }

    nonisolated enum Kind { case door, window, opening }

    nonisolated struct Gap {
        var kind: Kind
        var middle: PlanPoint
        var width: Double
        var line: Int

        /// An open door may be seen as an opening, so those two are the same.
        func isLike(_ other: Gap) -> Bool { (kind == .window) == (other.kind == .window) }
        var missing: Double {
            switch kind {
            case .door: Limits.doorMissing
            case .window: Limits.windowMissing
            case .opening: Limits.openingMissing
            }
        }
    }

    nonisolated struct Thing {
        var category: String
        var middle: PlanPoint
    }

    nonisolated struct Corner {
        var place: PlanPoint
        var angles: (Double, Double)
    }

    var turn: Double
    var middle: PlanPoint
    var lines: [Line] = []
    var gaps: [Gap] = []
    var things: [Thing] = []
    var corners: [Corner] = []
    var ground: Ground

    /// Shorter pieces are jogs and pillars, and too uncertain to say where a scan belongs.
    private static let shortest = 0.4

    init(_ plan: ScanPlan, floors: [[PlanPoint]]) {
        func isReal(_ point: PlanPoint) -> Bool { point.x.isFinite && point.y.isFinite && abs(point.x) < 1000 && abs(point.y) < 1000 }
        let walls = plan.walls.enumerated().filter { isReal($0.element.start) && isReal($0.element.end) && ($0.element.end - $0.element.start).length > 0.05 }
        let ends = walls.flatMap { [$0.element.start, $0.element.end] }
        let low = PlanPoint(x: ends.map(\.x).min() ?? 0, y: ends.map(\.y).min() ?? 0)
        let high = PlanPoint(x: ends.map(\.x).max() ?? 0, y: ends.map(\.y).max() ?? 0)
        middle = (low + high) * 0.5
        turn = -Self.mainDirection(walls.map(\.element))
        let own = Fit(turn: turn, shift: PlanPoint(x: 0, y: 0))
        let from = middle
        func moved(_ point: PlanPoint) -> PlanPoint { own(point - from) }

        var place = [Int: Int]()
        for (index, wall) in walls {
            place[index] = lines.count
            lines.append(Self.line(moved(wall.start), moved(wall.end)))
        }
        for (kind, openings) in [(Kind.door, plan.doors), (.window, plan.windows), (.opening, plan.openings)] {
            for opening in openings {
                guard let line = place[opening.wall], opening.width > 0.2, opening.width < 20, abs(opening.offset) < 1000 else { continue }
                let middle = lines[line].start + lines[line].along * (opening.offset + opening.width / 2)
                gaps.append(Gap(kind: kind, middle: middle, width: opening.width, line: line))
            }
        }
        // Chairs are moved about, and there are too many of them.
        things = plan.objects.filter { $0.category != "chair" && isReal($0.center) }.map { Thing(category: $0.category, middle: moved($0.center)) }
        let rooms = plan.rooms.map(\.center).filter(isReal).map(moved)
        ground = Ground(lines: lines, floors: floors.map { $0.filter(isReal).map(moved) }, known: rooms + things.map(\.middle))
        corners = Self.corners(lines)
    }

    static func line(_ start: PlanPoint, _ end: PlanPoint) -> Line {
        let run = end - start
        let length = max(run.length, 0.0001)
        var angle = atan2(run.y, run.x)
        if angle < 0 { angle += .pi }
        if angle >= .pi { angle -= .pi }
        return Line(start: start, end: end, along: run * (1 / length), length: length, angle: angle)
    }

    /// The direction most metres of wall have, a quarter turn being the same. Not the average of them all: a slanted wall that
    /// is only in one of the scans would pull it away.
    private static func mainDirection(_ walls: [ScanPlan.Wall]) -> Double {
        let quarter = Double.pi / 2
        var bins = Array(repeating: 0.0, count: 90)
        let all = walls.map { wall -> (angle: Double, length: Double) in
            let run = wall.end - wall.start
            var angle = atan2(run.y, run.x).truncatingRemainder(dividingBy: quarter)
            if angle < 0 { angle += quarter }
            return (angle, run.length)
        }
        for wall in all { bins[min(89, Int(wall.angle / quarter * 90))] += wall.length }
        let smooth = bins.indices.map { bin in (87...93).reduce(0.0) { $0 + bins[(bin + $1) % 90] } }
        let best = smooth.indices.max { smooth[$0] < smooth[$1] } ?? 0
        let middle = (Double(best) + 0.5) / 90 * quarter
        var (sum, weight) = (0.0, 0.0)
        for wall in all {
            let away = (wall.angle - middle).remainder(dividingBy: quarter)
            guard abs(away) < 5 * Double.pi / 180 else { continue }
            sum += away * wall.length * wall.length
            weight += wall.length * wall.length
        }
        return weight > 0 ? middle + sum / weight : middle
    }

    /// Where two walls meet, or would if they went on a little.
    private static func corners(_ lines: [Line]) -> [Corner] {
        var corners: [Corner] = []
        for one in lines.indices where lines[one].length >= shortest {
            for other in lines.indices where other > one && lines[other].length >= shortest {
                let (a, b) = (lines[one], lines[other])
                let across = a.along.x * b.along.y - a.along.y * b.along.x
                guard abs(across) > 0.4 else { continue }
                let from = b.start - a.start
                let onA = (from.x * b.along.y - from.y * b.along.x) / across
                let onB = (from.x * a.along.y - from.y * a.along.x) / across
                guard onA > -0.35, onA < a.length + 0.35, onB > -0.35, onB < b.length + 0.35 else { continue }
                corners.append(Corner(place: a.start + a.along * onA, angles: (a.angle, b.angle)))
            }
        }
        return corners
    }

    /// Two ways to lay this scan that come to the same thing.
    func isSame(_ one: Fit, _ other: Fit, within reach: Double) -> Bool {
        let (low, high) = (ground.low, ground.high)
        let ends = [low, high, PlanPoint(x: low.x, y: high.y), PlanPoint(x: high.x, y: low.y)]
        return ends.allSatisfy { (one($0) - other($0)).length < reach }
    }
}

/// What a scan has seen, as squares on the ground: where there are walls, and where it would have seen one had there been any.
private nonisolated struct Ground {
    /// Not seen; closed in by walls but maybe never scanned, as a closet between rooms; seen.
    static let unseen: UInt8 = 0, perhaps: UInt8 = 1, seen: UInt8 = 2

    var low = PlanPoint(x: 0, y: 0), high = PlanPoint(x: 0, y: 0)
    var size = 0.1
    var wide = 0, tall = 0
    var origin = PlanPoint(x: 0, y: 0)
    var state: [UInt8] = []
    /// One bit for every 15 degrees of direction a wall close by has.
    var walls: [UInt16] = []
    static let anyWall: UInt16 = 1 << 15
    /// The same as `state`, but a little in from the edge of what was seen, and nothing by a wall.
    var middles: [UInt8] = []
    /// Points spread over all that was seen, and how many square metres each stands for.
    var spots: [(place: PlanPoint, area: Double)] = []

    static func bit(_ angle: Double) -> UInt16 {
        1 << UInt16(((Int((angle * 12 / .pi).rounded()) % 12) + 12) % 12)
    }

    func index(_ point: PlanPoint) -> Int? {
        let (x, y) = ((point.x - origin.x) / size, (point.y - origin.y) / size)
        guard x >= 0, y >= 0, x < Double(wide), y < Double(tall) else { return nil }
        return Int(y) * wide + Int(x)
    }

    func state(at point: PlanPoint) -> UInt8 { index(point).map { state[$0] } ?? Self.unseen }

    /// How surely a wall that ran here would have stood in the middle of a room: `unseen` where it may well stand, which is by a
    /// wall, along the edge of what was seen, and where nobody has been.
    func open(at point: PlanPoint, across: PlanPoint) -> UInt8 {
        guard let here = index(point), walls[here] == 0 else { return Self.unseen }
        guard let one = index(point + across * 0.35), let other = index(point - across * 0.35) else { return Self.unseen }
        return min(state[here], state[one], state[other])
    }

    init(lines: [Shape.Line], floors: [[PlanPoint]], known: [PlanPoint]) {
        let ends = lines.flatMap { [$0.start, $0.end] }
        guard !ends.isEmpty else { return }
        low = PlanPoint(x: ends.map(\.x).min()!, y: ends.map(\.y).min()!)
        high = PlanPoint(x: ends.map(\.x).max()!, y: ends.map(\.y).max()!)
        // However odd the measures are, it stays small enough to go through.
        size = max(0.1, max(high.x - low.x, high.y - low.y) / 500)
        origin = low - PlanPoint(x: 0.6, y: 0.6)
        wide = Int((high.x - low.x + 1.2) / size) + 1
        tall = Int((high.y - low.y + 1.2) / size) + 1
        walls = Array(repeating: 0, count: wide * tall)
        var stops = Array(repeating: false, count: wide * tall)

        for line in lines {
            var bits = Self.bit(line.angle)
            // Close to the border between two directions it counts as both.
            for step in [-0.14, 0.14] { bits |= Self.bit(line.angle + step) }
            let reach = 0.3
            let (left, right) = (min(line.start.x, line.end.x) - reach, max(line.start.x, line.end.x) + reach)
            let (top, bottom) = (min(line.start.y, line.end.y) - reach, max(line.start.y, line.end.y) + reach)
            for row in max(0, Int((top - origin.y) / size))...min(tall - 1, max(0, Int((bottom - origin.y) / size))) {
                for column in max(0, Int((left - origin.x) / size))...min(wide - 1, max(0, Int((right - origin.x) / size))) {
                    let from = PlanPoint(x: origin.x + (Double(column) + 0.5) * size, y: origin.y + (Double(row) + 0.5) * size) - line.start
                    let along = from.dot(line.along)
                    let off = abs(from.dot(line.aside))
                    guard along > -reach, along < line.length + reach, off < reach else { continue }
                    let at = row * wide + column
                    walls[at] |= Self.anyWall
                    if off < 0.22, along > -0.1, along < line.length + 0.1 { walls[at] |= bits }
                    // A little past its ends, so that rooms are closed where corners do not quite meet.
                    if off < 0.12, along > -0.18, along < line.length + 0.18 { stops[at] = true }
                }
            }
        }
        look(stops, floors: floors, known: known)
    }

    private mutating func look(_ stops: [Bool], floors: [[PlanPoint]], known: [PlanPoint]) {
        // On how many of its four sides a square has a wall somewhere.
        var sides = Array(repeating: UInt8(0), count: wide * tall)
        for row in 0..<tall {
            for columns in [Array(0..<wide), Array((0..<wide).reversed())] {
                var passed = false
                for column in columns {
                    if stops[row * wide + column] { passed = true } else if passed { sides[row * wide + column] += 1 }
                }
            }
        }
        for column in 0..<wide {
            for rows in [Array(0..<tall), Array((0..<tall).reversed())] {
                var passed = false
                for row in rows {
                    if stops[row * wide + column] { passed = true } else if passed { sides[row * wide + column] += 1 }
                }
            }
        }

        // Rooms: squares one can walk between without going through a wall.
        var room = Array(repeating: -1, count: wide * tall)
        var rooms = 0
        var reached: [Int] = []
        for first in room.indices where room[first] < 0 && !stops[first] {
            room[first] = rooms
            reached.append(first)
            while let at = reached.popLast() {
                let (row, column) = (at / wide, at % wide)
                for next in [column > 0 ? at - 1 : -1, column < wide - 1 ? at + 1 : -1, row > 0 ? at - wide : -1, row < tall - 1 ? at + wide : -1]
                where next >= 0 && room[next] < 0 && !stops[next] {
                    room[next] = rooms
                    reached.append(next)
                }
            }
            rooms += 1
        }
        // The first is what lies outside, since the first square is out by the edge.
        var isKnown = Array(repeating: known.isEmpty, count: max(rooms, 1))
        for point in known {
            if let at = index(point), room[at] >= 0 { isKnown[room[at]] = true }
        }

        var inFloor = Array(repeating: false, count: wide * tall)
        for floor in floors where floor.count > 2 {
            for row in 0..<tall {
                let y = origin.y + (Double(row) + 0.5) * size
                var crossings: [Double] = []
                for corner in floor.indices {
                    let (a, b) = (floor[corner], floor[(corner + 1) % floor.count])
                    if (a.y > y) != (b.y > y) { crossings.append((b.x - a.x) * (y - a.y) / (b.y - a.y) + a.x) }
                }
                crossings.sort()
                for pair in stride(from: 0, to: crossings.count - 1, by: 2) {
                    let from = max(0, Int(((crossings[pair] - origin.x) / size).rounded(.up)))
                    let to = min(wide - 1, Int((crossings[pair + 1] - origin.x) / size))
                    guard from <= to else { continue }
                    for column in from...to { inFloor[row * wide + column] = true }
                }
            }
        }

        state = room.indices.map { at in
            guard room[at] >= 0 else { return Self.unseen }
            if room[at] > 0 { return isKnown[room[at]] ? Self.seen : Self.perhaps }
            // A room with a wall missing is open to what lies outside. Then the floor tells, if there are walls on most sides.
            guard sides[at] >= 3 else { return inFloor[at] ? Self.perhaps : Self.unseen }
            return inFloor[at] && isKnown[0] ? Self.seen : Self.perhaps
        }

        let away = Int((0.3 / size).rounded())
        middles = Array(repeating: Self.unseen, count: wide * tall)
        for row in away..<max(away, tall - away) {
            for at in (row * wide + away)..<max(row * wide + away, (row + 1) * wide - away) where walls[at] == 0 {
                middles[at] = min(state[at], state[at - away], state[at + away], state[at - away * wide], state[at + away * wide])
            }
        }

        // Every 20 cm, and a little sparser in a very large home.
        let step = max(1, Int((max(0.2, (Double(wide * tall) * size * size / 6000).squareRoot()) / size).rounded()))
        let area = pow(Double(step) * size, 2)
        for row in stride(from: step / 2, to: tall, by: step) {
            for column in stride(from: step / 2, to: wide, by: step) where state[row * wide + column] != Self.unseen {
                let place = PlanPoint(x: origin.x + (Double(column) + 0.5) * size, y: origin.y + (Double(row) + 0.5) * size)
                spots.append((place, state[row * wide + column] == Self.seen ? area : area / 2))
            }
        }
    }
}

// MARK: - Where to begin looking

private nonisolated extension ScanJoin {
    /// Places worth a closer look: where some corners, doors and windows of the two fall on each other, and where few walls
    /// of the second would stand in the middle of the first one's rooms.
    static func starts(_ there: Shape, on here: Shape) -> [Fit] {
        var starts: [(fit: Fit, worth: Double)] = []
        for turn in turns(there, on: here) { starts += shifts(turn, there, on: here) }
        return starts.sorted { $0.worth > $1.worth }.prefix(200).map(\.fit)
    }

    /// The turns that make many walls run the same way: four of them in most homes, more where walls are slanted.
    private static func turns(_ there: Shape, on here: Shape) -> [Double] {
        var bins = Array(repeating: 0.0, count: 180)
        var pairs: [(turn: Double, weight: Double)] = []
        for one in here.lines where one.length >= 0.6 {
            for other in there.lines where other.length >= 0.6 {
                var turn = one.angle - other.angle
                if turn < 0 { turn += .pi }
                let weight = min(one.length, other.length)
                pairs.append((turn, weight))
                bins[min(179, Int(turn * 180 / .pi))] += weight
            }
        }
        let smooth = bins.indices.map { bin in (178...182).reduce(0.0) { $0 + bins[(bin + $1) % 180] } }
        guard let most = smooth.max(), most > 0 else { return [] }
        var taken: [Int] = []
        for bin in smooth.indices.sorted(by: { smooth[$0] > smooth[$1] }) where smooth[bin] >= most * 0.15 && taken.count < 6 {
            if taken.allSatisfy({ min(abs($0 - bin), 180 - abs($0 - bin)) > 8 }) { taken.append(bin) }
        }
        return taken.flatMap { bin in
            let middle = (Double(bin) + 0.5) * .pi / 180
            var (sum, weight) = (0.0, 0.0)
            for pair in pairs {
                let away = (pair.turn - middle).remainder(dividingBy: .pi)
                if abs(away) < 0.07 {
                    sum += away * pair.weight
                    weight += pair.weight
                }
            }
            let turn = middle + (weight > 0 ? sum / weight : 0)
            return [turn, turn + .pi]
        }
    }

    private static let mostTried = 4000

    private static func shifts(_ turn: Double, _ there: Shape, on here: Shape) -> [(fit: Fit, worth: Double)] {
        let turned = Fit(turn: turn, shift: PlanPoint(x: 0, y: 0))
        func runsLike(_ one: Double, _ other: Double) -> Bool { abs((one - other - turn).remainder(dividingBy: .pi)) < 0.2 }
        // Every corner on every corner, and every door on every door: the right place gets many votes.
        let size = 0.2
        let reach = PlanPoint(x: (here.ground.high.x - here.ground.low.x) / 2, y: (here.ground.high.y - here.ground.low.y) / 2).length
            + PlanPoint(x: (there.ground.high.x - there.ground.low.x) / 2, y: (there.ground.high.y - there.ground.low.y) / 2).length + 1
        let step = max(size, reach / 200)
        let wide = Int(2 * reach / step) + 3
        var votes = Array(repeating: Float(0), count: wide * wide)
        var sumX = votes, sumY = votes
        func vote(_ shift: PlanPoint, _ weight: Float) {
            let (column, row) = (Int((shift.x + reach) / step) + 1, Int((shift.y + reach) / step) + 1)
            guard column > 0, row > 0, column < wide - 1, row < wide - 1 else { return }
            votes[row * wide + column] += weight
            sumX[row * wide + column] += weight * Float(shift.x)
            sumY[row * wide + column] += weight * Float(shift.y)
        }
        for corner in there.corners {
            let place = turned(corner.place)
            for other in here.corners
            where (runsLike(other.angles.0, corner.angles.0) && runsLike(other.angles.1, corner.angles.1))
                || (runsLike(other.angles.0, corner.angles.1) && runsLike(other.angles.1, corner.angles.0)) {
                vote(other.place - place, 1)
            }
        }
        for gap in there.gaps {
            let place = turned(gap.middle)
            for other in here.gaps where other.isLike(gap) && abs(other.width - gap.width) < 0.3
                && runsLike(here.lines[other.line].angle, there.lines[gap.line].angle) {
                vote(other.middle - place, 1.5)
            }
        }

        // The places with the most votes, together with those beside them. So many are tried that the right one is among them
        // also when there are only one or two corners to go by.
        var places: [(at: Int, votes: Float)] = []
        for row in 1..<(wide - 1) {
            for at in (row * wide + 1)..<(row * wide + wide - 1) where votes[at] > 0 {
                let sum = votes[(at - wide - 1)...(at - wide + 1)].reduce(0, +) + votes[(at - 1)...(at + 1)].reduce(0, +) + votes[(at + wide - 1)...(at + wide + 1)].reduce(0, +)
                places.append((at, sum))
            }
        }
        if places.count > mostTried { places = Array(places.sorted { $0.votes > $1.votes }.prefix(mostTried)) }

        // The second scan's walls as points, to be tried in all of them.
        var points: [(x: Double, y: Double, bit: UInt16)] = []
        let metres = there.lines.reduce(0) { $0 + $1.length }
        let apart = max(0.3, metres / 400)
        for line in there.lines where line.length >= 0.4 {
            let count = max(1, Int((line.length / apart).rounded()))
            let bit = Ground.bit(line.angle + turn)
            for index in 0..<count {
                let point = turned(line.start + line.along * ((Double(index) + 0.5) * line.length / Double(count)))
                points.append((point.x, point.y, bit))
            }
        }
        let ground = here.ground
        var found: [(fit: Fit, worth: Double)] = []
        ground.middles.withUnsafeBufferPointer { middles in
            ground.walls.withUnsafeBufferPointer { walls in
                for (at, sum) in places {
                    var (x, y) = (Float(0), Float(0))
                    for near in [at - wide - 1, at - wide, at - wide + 1, at - 1, at, at + 1, at + wide - 1, at + wide, at + wide + 1] {
                        x += sumX[near]
                        y += sumY[near]
                    }
                    let shift = PlanPoint(x: Double(x / sum), y: Double(y / sum))
                    let (left, top) = (shift.x - ground.origin.x, shift.y - ground.origin.y)
                    var (on, against, doubtful) = (0.0, 0.0, 0.0)
                    for point in points {
                        let (px, py) = ((point.x + left) / ground.size, (point.y + top) / ground.size)
                        guard px >= 0, py >= 0, px < Double(ground.wide), py < Double(ground.tall) else { continue }
                        let square = Int(py) * ground.wide + Int(px)
                        if walls[square] & point.bit != 0 {
                            on += apart
                        } else if middles[square] == Ground.seen {
                            against += apart
                        } else if middles[square] == Ground.perhaps {
                            doubtful += apart
                        }
                    }
                    // As much as a room has around it. More would let a place in the middle of the home push out the right one.
                    let worth = min(on, 12) - 1.5 * against - min(Limits.mostDoubt, 0.15 * doubtful) + 0.2 * Double(min(sum, 12))
                    if on >= 2, worth > 1 { found.append((Fit(turn: turn, shift: shift), worth)) }
                }
            }
        }
        // Only the best of those that lie side by side.
        var kept: [(fit: Fit, worth: Double)] = []
        for one in found.sorted(by: { $0.worth > $1.worth }) where kept.count < 60 {
            if kept.allSatisfy({ ($0.fit.shift - one.fit.shift).length > 0.25 }) { kept.append(one) }
        }
        return kept
    }
}

// MARK: - Settling into place

private nonisolated extension ScanJoin {
    /// Moved a little, turned a little and made a little larger or smaller until the walls lie as well as they can on each other.
    static func settled(_ start: Fit, _ there: Shape, on here: Shape) -> Fit {
        var fit = start
        for reach in [0.4, 0.3, 0.22, 0.22] {
            let c = cos(fit.turn), s = sin(fit.turn)
            // One row for every measure that should be zero: what a shift, a turn and a scale do to it.
            var rows: [(miss: Double, weight: Double, at: PlanPoint, across: PlanPoint)] = []
            for line in there.lines where line.length >= 0.4 {
                let from = fit(line.start)
                let along = PlanPoint(x: line.along.x * c - line.along.y * s, y: line.along.x * s + line.along.y * c)
                let length = line.length * fit.scale
                var best: (off: Double, one: PlanPoint, other: PlanPoint, line: Int, shared: Double)?
                for (index, wall) in here.lines.enumerated() where wall.length >= 0.4 {
                    guard abs(along.dot(wall.along)) > 0.97 else { continue }
                    let (a, b) = ((wall.start - from).dot(along), (wall.end - from).dot(along))
                    let (begins, ends) = (max(0, min(a, b)), min(length, max(a, b)))
                    guard ends - begins > 0.3 else { continue }
                    let (one, other) = (from + along * begins, from + along * ends)
                    let off = abs(((one + other) * 0.5 - wall.start).dot(wall.aside))
                    guard off < reach else { continue }
                    // A long stretch a little off says more than a short one just on it.
                    if off - 0.02 * min(ends - begins, 3) < (best.map { $0.off - 0.02 * min($0.shared, 3) } ?? .infinity) {
                        best = (off, one, other, index, ends - begins)
                    }
                }
                guard let best else { continue }
                let wall = here.lines[best.line]
                for point in [best.one, best.other] {
                    let miss = (point - wall.start).dot(wall.aside)
                    let weight = min(best.shared, 2) / (1 + (miss / 0.1) * (miss / 0.1))
                    rows.append((miss, weight, point, wall.aside))
                }
            }
            for gap in there.gaps {
                let place = fit(gap.middle)
                let along = there.lines[gap.line].along
                let direction = PlanPoint(x: along.x * c - along.y * s, y: along.x * s + along.y * c)
                var best: (away: Double, miss: Double, along: PlanPoint)?
                for other in here.gaps where other.isLike(gap) {
                    let wall = here.lines[other.line]
                    guard abs(direction.dot(wall.along)) > 0.97, abs((place - other.middle).dot(wall.aside)) < reach else { continue }
                    let miss = (place - other.middle).dot(wall.along)
                    if abs(miss) < reach, abs(miss) < (best?.away ?? .infinity) { best = (abs(miss), miss, wall.along) }
                }
                if let best { rows.append((best.miss, 0.5 / (1 + (best.miss / 0.15) * (best.miss / 0.15)), place, best.along)) }
            }
            guard rows.count > 3 else { return fit }

            let total = rows.reduce(0) { $0 + $1.weight }
            let middle = rows.reduce(PlanPoint(x: 0, y: 0)) { $0 + $1.at * ($1.weight / total) }
            var table = Array(repeating: SIMD4<Double>.zero, count: 4)
            var right = SIMD4<Double>.zero
            for index in rows.indices {
                let (at, across) = (rows[index].at - middle, rows[index].across)
                let row = SIMD4(across.x, across.y, across.y * at.x - across.x * at.y, across.dot(at))
                for one in 0..<4 { table[one] += row * (row[one] * rows[index].weight) }
                right -= row * (rows[index].miss * rows[index].weight)
            }
            // The scale is believed to be right until the walls clearly say something else.
            let hold = pow(0.05 / Limits.scaleNoise, 2)
            table[3][3] += hold
            right[3] -= hold * (fit.scale - 1)
            for one in 0..<4 { table[one][one] += 0.001 }
            guard let change = solve(table, right) else { return fit }

            let turn = min(max(change[2], -0.1), 0.1)
            let scale = min(max(fit.scale * (1 + change[3]), 1 - Limits.mostScale), 1 + Limits.mostScale)
            let grown = scale / fit.scale
            let old = fit.shift - middle
            fit.shift = PlanPoint(
                x: (old.x * cos(turn) - old.y * sin(turn)) * grown + middle.x + change[0],
                y: (old.x * sin(turn) + old.y * cos(turn)) * grown + middle.y + change[1]
            )
            fit.turn += turn
            fit.scale = scale
        }
        return fit
    }

    private static func solve(_ table: [SIMD4<Double>], _ right: SIMD4<Double>) -> SIMD4<Double>? {
        var (table, right) = (table, right)
        for column in 0..<4 {
            let pivot = (column..<4).max { abs(table[$0][column]) < abs(table[$1][column]) }!
            guard abs(table[pivot][column]) > 1e-9 else { return nil }
            table.swapAt(column, pivot)
            (right[column], right[pivot]) = (right[pivot], right[column])
            for row in 0..<4 where row != column {
                let part = table[row][column] / table[column][column]
                table[row] -= table[column] * part
                right[row] -= right[column] * part
            }
        }
        return SIMD4(right[0] / table[0][0], right[1] / table[1][1], right[2] / table[2][2], right[3] / table[3][3])
    }
}

// MARK: - Judging a place

private nonisolated extension ScanJoin {
    /// What one scan's walls find in the other.
    nonisolated struct Compared {
        /// For every wall: how much of it lies on a wall of the other, how far beside it, and which wall that is.
        var on: [(length: Double, off: Double, wall: Int)]
        var against: Double
        /// Metres of wall in a place that is closed in by the other scan's walls, but where it may never have been.
        var doubtful = 0.0
    }

    /// Every wall of one scan laid on the other. What finds no wall there speaks against the place, if the other scan had seen it.
    static func compare(_ one: Shape, _ fit: Fit, with other: Shape) -> Compared {
        let c = cos(fit.turn), s = sin(fit.turn)
        var result = Compared(on: [], against: 0)
        for line in one.lines {
            guard line.length >= 0.4 else {
                result.on.append((0, 0, -1))
                continue
            }
            let from = fit(line.start)
            let along = PlanPoint(x: line.along.x * c - line.along.y * s, y: line.along.x * s + line.along.y * c)
            let length = line.length * fit.scale
            var stretches: [(from: Double, to: Double, off: Double, wall: Int)] = []
            for (index, wall) in other.lines.enumerated() where wall.length >= 0.2 {
                guard abs(along.dot(wall.along)) > 0.975 else { continue }
                let (a, b) = ((wall.start - from).dot(along), (wall.end - from).dot(along))
                let (begins, ends) = (max(0, min(a, b)), min(length, max(a, b)))
                guard ends - begins > 0.1 else { continue }
                let off = abs((from + along * ((begins + ends) / 2) - wall.start).dot(wall.aside))
                if off < Limits.sameWall { stretches.append((begins, ends, off, index)) }
            }
            // The nearest wall for every little piece.
            let count = max(2, Int(length / 0.1))
            var (on, off, missing) = (0.0, 0.0, 0.0)
            var most = (length: 0.0, wall: -1)
            var lengths: [Int: Double] = [:]
            for index in 0..<count {
                let place = (Double(index) + 0.5) * length / Double(count)
                var best: (off: Double, wall: Int)?
                for stretch in stretches where place > stretch.from - 0.08 && place < stretch.to + 0.08 && stretch.off < (best?.off ?? .infinity) {
                    best = (stretch.off, stretch.wall)
                }
                if let best {
                    on += length / Double(count)
                    off += best.off * length / Double(count)
                    lengths[best.wall, default: 0] += length / Double(count)
                } else {
                    let open = other.ground.open(at: from + along * place, across: PlanPoint(x: -along.y, y: along.x))
                    if open == Ground.seen { missing += length / Double(count) } else if open == Ground.perhaps { result.doubtful += length / Double(count) }
                }
            }
            for (wall, length) in lengths where length > most.length { most = (length, wall) }
            result.on.append((on, on > 0 ? off / on : 0, most.wall))
            result.against += Limits.wallMissing * min(1, max(0, missing - 0.25) / 1.2)
        }
        return result
    }

    private static let beside = [PlanPoint(x: 0.25, y: 0), PlanPoint(x: -0.25, y: 0), PlanPoint(x: 0, y: 0.25), PlanPoint(x: 0, y: -0.25)]

    static func judged(_ fit: Fit, _ there: Shape, on here: Shape) -> Judged? {
        let back = fit.back

        // What both have seen, and what only the second has. A strip along a wall that lies a little to the side is not new.
        var (shared, new) = (0.0, 0.0)
        for spot in there.ground.spots {
            let place = fit(spot.place)
            let state = here.ground.state(at: place)
            if state == Ground.seen {
                shared += spot.area
            } else {
                if state == Ground.perhaps { shared += spot.area / 2 }
                if !Self.beside.contains(where: { here.ground.state(at: place + $0) == Ground.seen }) { new += spot.area }
            }
        }
        guard shared >= Limits.leastShared else { return nil }

        let mine = compare(there, fit, with: here)
        let theirs = compare(here, back, with: there)
        // Many new rooms may well lie in the middle of the home, so all of them together only say a little.
        var against = mine.against + theirs.against + min(Limits.mostDoubt, 0.15 * (mine.doubtful + theirs.doubtful))
        var agrees = 0.0

        // Walls. Several pieces on one line say little more than one of them.
        var used: [Shape.Line] = []
        for index in there.lines.indices.sorted(by: { mine.on[$0].length > mine.on[$1].length }) {
            let on = mine.on[index]
            guard on.length > 0.3, on.wall >= 0 else { continue }
            let wall = here.lines[on.wall]
            let isNew = !used.contains { abs($0.along.dot(wall.along)) > 0.97 && abs((wall.start - $0.start).dot($0.aside)) < Limits.sameWall }
            if isNew { used.append(wall) }
            let share = min(1, on.length / 1.2)
            agrees += Limits.wallWorth * share * (isNew ? 1 : 0.25)
            // Half a wall's noise is nothing to speak of.
            against += share * min(3, max(0, pow(on.off / Limits.wallNoise, 2) / 2 - 1))
        }
        // One that only runs along the other, or stands in a corner of it, can lie anywhere.
        guard used.count > 2, used.contains(where: { abs($0.along.dot(used[0].along)) < 0.9 }) else { return nil }

        // Doors and windows, where both have seen the wall they are in.
        var taken = Set<Int>()
        for gap in there.gaps {
            let place = fit(gap.middle)
            let direction = there.lines[gap.line].along
            let along = PlanPoint(x: direction.x * cos(fit.turn) - direction.y * sin(fit.turn), y: direction.x * sin(fit.turn) + direction.y * cos(fit.turn))
            guard hasWall(at: place, along: along, here) else { continue }
            var best: (away: Double, gap: Int)?
            for (index, other) in here.gaps.enumerated() where !taken.contains(index) {
                let wall = here.lines[other.line]
                guard abs(along.dot(wall.along)) > 0.94, abs((place - other.middle).dot(wall.aside)) < Limits.sameWall else { continue }
                let away = abs((place - other.middle).dot(wall.along))
                if away < Limits.openingReach, away < (best?.away ?? .infinity) { best = (away, index) }
            }
            guard let best else {
                against += gap.missing
                continue
            }
            taken.insert(best.gap)
            let other = here.gaps[best.gap]
            if other.isLike(gap) {
                let off = pow(best.away / Limits.openingNoise, 2) / 2 + pow((other.width - gap.width) / 0.2, 2) / 2
                agrees += Limits.openingWorth / (1 + max(0, off - 1))
                against += min(gap.missing, max(0, off - 1.5))
            } else {
                // A glass door can be taken for a window.
                against += 0.5
            }
        }
        for (index, gap) in here.gaps.enumerated() where !taken.contains(index) {
            let place = back(gap.middle)
            let direction = here.lines[gap.line].along
            let along = PlanPoint(x: direction.x * cos(back.turn) - direction.y * sin(back.turn), y: direction.x * sin(back.turn) + direction.y * cos(back.turn))
            guard hasWall(at: place, along: along, there) else { continue }
            // Two scanned rooms give their door twice, once in each room's wall.
            let isTwin = taken.contains { (here.gaps[$0].middle - gap.middle).length < 0.45 && here.gaps[$0].isLike(gap) }
            if !isTwin { against += gap.missing }
        }

        // What stands in the rooms.
        var (things, missing) = (0.0, 0.0)
        var met = Set<Int>()
        for thing in there.things {
            let place = fit(thing.middle)
            guard let square = here.ground.index(place), here.ground.state[square] == Ground.seen else { continue }
            if let same = here.things.indices.first(where: { !met.contains($0) && here.things[$0].category == thing.category && (here.things[$0].middle - place).length < 0.45 }) {
                met.insert(same)
                things += Limits.thingWorth
            } else {
                missing += Limits.thingMissing
            }
        }
        for (index, thing) in here.things.enumerated() where !met.contains(index) {
            if let square = there.ground.index(back(thing.middle)), there.ground.state[square] == Ground.seen { missing += Limits.thingMissing }
        }
        agrees += min(things, 4)
        against += min(missing, 3)

        // Where the two share much, some of it is always missing in one of them: what counts is how large a part.
        against *= min(1, Limits.mostWorth / max(agrees, 1))
        var worth = min(agrees, Limits.mostWorth) - against - pow((fit.scale - 1) / Limits.scaleNoise, 2) / 8
        if new < Limits.leastNew { worth -= Limits.nothingNew }

        // From the two scans' own planes back to how they came.
        let turn = there.turn + fit.turn - here.turn
        let whole = Fit(turn: turn, scale: fit.scale, shift: PlanPoint(x: 0, y: 0))
        let shift = Fit(turn: -here.turn, shift: here.middle)(fit.shift) - whole(there.middle)
        let place = Place(
            turn: turn.remainder(dividingBy: 2 * .pi), shift: shift, scale: fit.scale, sureness: 0, sharedArea: shared, newArea: new
        )
        return Judged(place: place, worth: worth, agrees: agrees, against: against, openings: taken.count)
    }

    /// The other scan has a wall here, so it would have seen a door in it.
    private static func hasWall(at place: PlanPoint, along: PlanPoint, _ shape: Shape) -> Bool {
        shape.lines.contains { wall in
            guard abs(along.dot(wall.along)) > 0.94, abs((place - wall.start).dot(wall.aside)) < Limits.sameWall else { return false }
            let on = (place - wall.start).dot(wall.along)
            return on > 0.1 && on < wall.length - 0.1
        }
    }
}

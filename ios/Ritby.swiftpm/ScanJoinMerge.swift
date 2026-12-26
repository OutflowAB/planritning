import Foundation

// "Ett rum till": the two scans as one plan, when the place has been found (ScanJoin.swift) and the person has said that it is right.
// The first scan stays exactly as it was: nothing in it is moved, so what has been looked at and named does not change. Of the
// second only what is new is added. The plan that comes out can be joined with a third scan in the same way.

nonisolated extension ScanJoin {
    nonisolated struct Joined: Equatable {
        /// In the first scan's own measures. Its walls come first and keep their numbers. `floor` is empty, for it can only hold one.
        var plan: ScanPlan
        /// The floor each scan saw, for `floors` in the plan the web takes.
        var floors: [[PlanPoint]]
        /// The pieces of wall that came with the second scan, to show in another colour.
        var added: [Stretch]
    }

    /// A piece of a wall in the joined plan, in metres from the wall's start.
    nonisolated struct Stretch: Equatable {
        var wall: Int
        var from: Double
        var to: Double
    }

    /// `floors` is what the first scan has seen when it is itself joined from several.
    static func join(_ second: ScanPlan, to first: ScanPlan, at place: Place, floors: [[PlanPoint]]? = nil) -> Joined {
        let new = second.placed(place)
        var joining = Joining(first)
        for wall in new.walls { joining.add(wall) }
        joining.closeCorners()
        for (kind, openings) in [(MeasuredOpening.Kind.door, new.doors), (.window, new.windows), (.opening, new.openings)] {
            for opening in openings { joining.add(opening, as: kind, from: new) }
        }

        var plan = joining.plan
        plan.objects = first.objects + things(new.objects, notIn: first.objects)
        plan.rooms = rooms(first.rooms, and: new.rooms, walls: plan.walls)
        plan.floor = nil
        return Joined(plan: plan, floors: (floors ?? first.floor.map { [$0] } ?? []) + (new.floor.map { [$0] } ?? []), added: joining.added)
    }

    /// What stands in the second scan and not in the first. One is met by one, so that four chairs do not become five.
    private static func things(_ new: [ScanPlan.Object], notIn old: [ScanPlan.Object]) -> [ScanPlan.Object] {
        var pairs: [(new: Int, old: Int, away: Double)] = []
        for (index, thing) in new.enumerated() {
            for (other, there) in old.enumerated() where there.category == thing.category {
                let away = (thing.center - there.center).length
                // A large thing may be seen half in one of the scans, and its middle is then somewhere else.
                if away < 0.4 || there.covers(thing.center) || thing.covers(there.center) { pairs.append((index, other, away)) }
            }
        }
        var (met, taken) = (Set<Int>(), Set<Int>())
        for pair in pairs.sorted(by: { $0.away < $1.away }) where !met.contains(pair.new) {
            // A cupboard that one scan has in one piece and the other in two is there once.
            guard !taken.contains(pair.old) || old[pair.old].covers(new[pair.new].center) else { continue }
            met.insert(pair.new)
            taken.insert(pair.old)
        }
        return new.indices.filter { !met.contains($0) }.map { new[$0] }
    }

    private static let unnamed = "Rum"

    /// The names of the first scan stay. A room it could only call "Rum" gets the second one's name, if that has a better one.
    private static func rooms(_ old: [ScanPlan.Room], and new: [ScanPlan.Room], walls: [ScanPlan.Wall]) -> [ScanPlan.Room] {
        var rooms = old
        var taken = Set<Int>()
        for room in new {
            let same = old.indices.filter { index in
                let away = (old[index].center - room.center).length
                let isLike = old[index].name == room.name
                // In an open room there may be a kitchen and a place to eat, so other names close by are other rooms.
                let reach = isLike ? 3 : old[index].name == unnamed || room.name == unnamed ? 2.5 : 1.2
                return !taken.contains(index) && away < reach && !walls.contains { $0.isBetween(old[index].center, room.center) }
            }.min { (old[$0].center - room.center).length < (old[$1].center - room.center).length }
            guard let same else {
                rooms.append(room)
                continue
            }
            taken.insert(same)
            if rooms[same].name == unnamed { rooms[same].name = room.name }
        }
        return rooms
    }
}

/// The first scan while the second is being added to it.
private nonisolated struct Joining {
    typealias Limits = ScanJoin.Limits

    private(set) var plan: ScanPlan
    private(set) var added: [ScanJoin.Stretch] = []
    /// How many of the walls are the first scan's own.
    private let own: Int
    /// For every wall of the second scan, in order: which wall each piece of it has become.
    private var became: [[(from: Double, to: Double, wall: Int)]] = []
    /// Ends that are new, and may have to be moved a little to meet a wall. `new` is how much of the wall by that end is the
    /// second scan's: no more than that may be taken away again.
    private var ends: [(wall: Int, isStart: Bool, new: Double)] = []

    /// Shorter pieces than this, left over where a wall ends a little later in one scan than in the other, are nothing.
    private static let scrap = 0.25
    /// How far a new wall's end is moved to meet another wall: a thick wall between two rooms that were scanned from one side each.
    private static let toCorner = 0.35

    init(_ first: ScanPlan) {
        plan = first
        own = first.walls.count
    }

    /// A wall of the second scan, already in its place.
    mutating func add(_ wall: ScanPlan.Wall) {
        let run = wall.end - wall.start
        let length = run.length
        guard length > 0.01, length.isFinite else {
            became.append([])
            return
        }
        let along = run * (1 / length)

        // Which walls of the first scan it is the same as, the nearest first.
        var same: [(from: Double, to: Double, wall: Int, off: Double)] = []
        for index in 0..<own {
            let other = plan.walls[index]
            let there = other.end - other.start
            guard there.length > 0.01 else { continue }
            // The direction of a very short wall says little.
            let most = min(length, there.length) < 0.6 ? 0.9 : cos(Limits.sameDirection * .pi / 180)
            guard abs(along.dot(there) / there.length) > most else { continue }
            let (a, b) = ((other.start - wall.start).dot(along), (other.end - wall.start).dot(along))
            let (from, to) = (max(0, min(a, b)), min(length, max(a, b)))
            guard to - from > min(0.3, 0.5 * min(length, there.length)) else { continue }
            let middle = wall.start + along * ((from + to) / 2)
            let off = (other.nearest(to: middle) - middle).length
            if off < Limits.sameWall { same.append((from, to, index, off)) }
        }
        var pieces: [(from: Double, to: Double, wall: Int)] = []
        for one in same.sorted(by: { $0.off < $1.off }) {
            for free in Self.free(one.from, one.to, besides: pieces) where free.to - free.from > 0.05 { pieces.append((free.from, free.to, one.wall)) }
        }
        pieces.sort { $0.from < $1.from }

        guard !pieces.isEmpty else {
            became.append([(0, length, append(wall))])
            return
        }
        // What is left of it is new: the wall goes on where the first scan ended.
        for left in Self.free(0, length, besides: pieces) where left.to - left.from >= Self.scrap {
            let before = pieces.last { $0.to <= left.from + 0.001 }
            let goesOn = before ?? pieces.first { $0.from >= left.to - 0.001 }!
            let (near, far) = before != nil ? (left.from, left.to) : (left.to, left.from)
            let index = goOn(goesOn.wall, from: wall.start + along * near, to: wall.start + along * far, thickness: wall.thickness)
            pieces.append((left.from, left.to, index))
        }
        became.append(pieces.sorted { $0.from < $1.from })
    }

    /// Makes a wall of the first scan longer. The two scans may have it a little to the side of each other, and it is still straight.
    private mutating func goOn(_ index: Int, from near: PlanPoint, to far: PlanPoint, thickness: Double?) -> Int {
        let wall = plan.walls[index]
        let length = (wall.end - wall.start).length
        let along = (wall.end - wall.start) * (1 / length)
        let onWall = wall.start + along * (near - wall.start).dot(along)
        let to = far + (onWall - near)
        let place = (to - wall.start).dot(along)
        let aside = abs((to - wall.start).dot(PlanPoint(x: -along.y, y: along.x)))
        if aside < 0.12, place > length {
            plan.walls[index].end = wall.start + along * place
            added.append(.init(wall: index, from: length, to: place))
            ends.append((index, false, place - length))
            return index
        }
        if aside < 0.12, place < 0 {
            let longer = -place
            plan.walls[index].start = wall.start - along * longer
            shift(index, by: longer)
            added.append(.init(wall: index, from: 0, to: longer))
            ends.append((index, true, longer))
            return index
        }
        return append(ScanPlan.Wall(start: onWall, end: to, thickness: thickness))
    }

    private mutating func append(_ wall: ScanPlan.Wall) -> Int {
        let index = plan.walls.count
        plan.walls.append(wall)
        added.append(.init(wall: index, from: 0, to: (wall.end - wall.start).length))
        ends += [(index, true, .infinity), (index, false, .infinity)]
        return index
    }

    /// The wall has begun earlier, so all that is in it lies farther from its start.
    private mutating func shift(_ index: Int, by longer: Double) {
        func moved(_ openings: [ScanPlan.Opening]) -> [ScanPlan.Opening] {
            openings.map { $0.wall == index ? .init(wall: index, offset: ($0.offset + longer).roundedToMillimetre, width: $0.width) : $0 }
        }
        (plan.doors, plan.windows, plan.openings) = (moved(plan.doors), moved(plan.windows), moved(plan.openings))
        added = added.map { $0.wall == index ? .init(wall: index, from: $0.from + longer, to: $0.to + longer) : $0 }
    }

    private static func free(
        _ from: Double, _ to: Double, besides pieces: [(from: Double, to: Double, wall: Int)]
    ) -> [(from: Double, to: Double)] {
        var free: [(from: Double, to: Double)] = []
        var reached = from
        for piece in pieces.sorted(by: { $0.from < $1.from }) where piece.to > reached && piece.from < to {
            if piece.from > reached { free.append((reached, piece.from)) }
            reached = piece.to
        }
        if reached < to { free.append((reached, to)) }
        return free
    }

    /// A new wall that met one which is now the first scan's own ends some centimetres short of it, or beyond it.
    mutating func closeCorners() {
        for (index, isStart, new) in ends {
            let wall = plan.walls[index]
            let length = (wall.end - wall.start).length
            guard length > 0.01 else { continue }
            let out = (isStart ? wall.start - wall.end : wall.end - wall.start) * (1 / length)
            let end = isStart ? wall.start : wall.end
            var best: Double?
            for (other, there) in plan.walls.enumerated() where other != index {
                let run = there.end - there.start
                guard run.length > 0.01 else { continue }
                let axis = run * (1 / run.length)
                let across = out.x * axis.y - out.y * axis.x
                guard abs(across) > 0.5 else { continue }
                let from = there.start - end
                let further = (from.x * axis.y - from.y * axis.x) / across
                let place = (end + out * further - there.start).dot(axis)
                guard place > -Self.toCorner, place < run.length + Self.toCorner else { continue }
                if abs(further) < abs(best ?? .infinity) { best = further }
            }
            guard let best, abs(best) < Self.toCorner else { continue }
            // The first scan's own part of the wall is never made shorter.
            let further = max(best, -new)
            guard abs(further) > 0.001, length + further > 0.05 else { continue }
            if isStart {
                plan.walls[index].start = end + out * further
                shift(index, by: further)
            } else {
                plan.walls[index].end = end + out * further
            }
            stretch(index, by: further, atStart: isStart)
        }
        added.removeAll { $0.to - $0.from < 0.01 }
    }

    /// The new pieces follow when the wall's end is moved.
    private mutating func stretch(_ index: Int, by longer: Double, atStart: Bool) {
        let length = (plan.walls[index].end - plan.walls[index].start).length
        for one in added.indices where added[one].wall == index {
            if atStart, abs(added[one].from - longer) < 0.002 { added[one].from = 0 }
            if !atStart, abs(added[one].to - (length - longer)) < 0.002 { added[one].to = length }
        }
    }

    /// A door, window or opening of the second scan, which is there already or goes into the wall its own has become.
    mutating func add(_ opening: ScanPlan.Opening, as kind: MeasuredOpening.Kind, from new: ScanPlan) {
        guard new.walls.indices.contains(opening.wall), !became[opening.wall].isEmpty, opening.width > 0.05 else { return }
        let wall = new.walls[opening.wall]
        let along = (wall.end - wall.start) * (1 / (wall.end - wall.start).length)
        let place = opening.offset + opening.width / 2
        let middle = wall.start + along * place
        if isThere(middle, along, opening.width, kind) { return }

        let piece = became[opening.wall].min { Self.away(place, $0) < Self.away(place, $1) }!
        let target = plan.walls[piece.wall]
        let length = (target.end - target.start).length
        let on = (middle - target.start).dot((target.end - target.start) * (1 / length))
        var (from, to) = (max(0, on - opening.width / 2), min(length, on + opening.width / 2))
        // Beside what is in the wall already, never over it.
        for other in (plan.doors + plan.windows + plan.openings) where other.wall == piece.wall {
            let (begins, ends) = (other.offset, other.offset + other.width)
            guard begins < to, ends > from else { continue }
            if (begins + ends) / 2 < (from + to) / 2 { from = max(from, ends) } else { to = min(to, begins) }
        }
        guard to - from >= min(0.4, opening.width * 0.6) else { return }
        let placed = ScanPlan.Opening(wall: piece.wall, offset: from.roundedToMillimetre, width: (to - from).roundedToMillimetre)
        switch kind {
        case .door: plan.doors.append(placed)
        case .window: plan.windows.append(placed)
        case .opening: plan.openings.append(placed)
        }
    }

    private static func away(_ place: Double, _ piece: (from: Double, to: Double, wall: Int)) -> Double {
        max(0, piece.from - place, place - piece.to)
    }

    /// The same door is in the plan, seen in the first scan or from the other side of the wall. If the first scan only saw an
    /// opening where the second found a door, it is a door.
    private mutating func isThere(_ middle: PlanPoint, _ along: PlanPoint, _ width: Double, _ kind: MeasuredOpening.Kind) -> Bool {
        func same(_ openings: [ScanPlan.Opening]) -> Int? {
            openings.firstIndex { opening in
                guard plan.walls.indices.contains(opening.wall) else { return false }
                let wall = plan.walls[opening.wall]
                let length = (wall.end - wall.start).length
                guard length > 0.01 else { return false }
                let axis = (wall.end - wall.start) * (1 / length)
                let from = middle - (wall.start + axis * (opening.offset + opening.width / 2))
                guard abs(axis.dot(along)) > 0.94, abs(from.dot(PlanPoint(x: -axis.y, y: axis.x))) < Limits.sameWall + 0.05 else { return false }
                // Two of the same kind have at least a third of the narrower one in common.
                return (width + opening.width) / 2 - abs(from.dot(axis)) > min(width, opening.width) / 3
            }
        }
        if same(plan.doors) != nil || same(plan.windows) != nil { return true }
        guard let open = same(plan.openings) else { return false }
        if kind == .door, open < plan.openings.count { plan.doors.append(plan.openings.remove(at: open)) }
        return true
    }
}

private nonisolated extension ScanPlan {
    /// The whole scan laid in its place on the first.
    func placed(_ place: ScanJoin.Place) -> ScanPlan {
        var plan = self
        for index in walls.indices {
            plan.walls[index].start = place.onFirst(walls[index].start)
            plan.walls[index].end = place.onFirst(walls[index].end)
        }
        func sized(_ openings: [Opening]) -> [Opening] {
            openings.map { .init(wall: $0.wall, offset: $0.offset * place.scale, width: $0.width * place.scale) }
        }
        (plan.doors, plan.windows, plan.openings) = (sized(doors), sized(windows), sized(openings))
        for index in rooms.indices {
            plan.rooms[index].center = place.onFirst(rooms[index].center)
            plan.rooms[index].outline = rooms[index].outline?.map(place.onFirst)
        }
        for index in objects.indices {
            plan.objects[index].center = place.onFirst(objects[index].center)
            plan.objects[index].rotation = (objects[index].rotation + place.turn * 180 / .pi).remainder(dividingBy: 360)
        }
        plan.floor = floor?.map(place.onFirst)
        return plan
    }
}

private nonisolated extension ScanPlan.Wall {
    func nearest(to point: PlanPoint) -> PlanPoint {
        let run = end - start
        let part = (point - start).dot(run) / max(run.dot(run), 0.0001)
        return start + run * min(max(part, 0), 1)
    }

    /// Stands between two points, so they are not in the same room.
    func isBetween(_ one: PlanPoint, _ other: PlanPoint) -> Bool {
        func side(_ a: PlanPoint, _ b: PlanPoint, _ c: PlanPoint) -> Double { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
        return side(start, end, one) * side(start, end, other) < 0 && side(one, other, start) * side(one, other, end) < 0
    }
}

private nonisolated extension ScanPlan.Object {
    func covers(_ point: PlanPoint) -> Bool {
        let angle = rotation * .pi / 180
        let from = point - center
        return abs(from.x * cos(angle) + from.y * sin(angle)) < width / 2 && abs(from.y * cos(angle) - from.x * sin(angle)) < depth / 2
    }
}

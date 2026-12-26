import Foundation

/// What a finger has come down on.
nonisolated enum SheetTarget: Hashable, Identifiable, Sendable {
    /// A number in `scan.walls`.
    case unseen(Int)
    case door(Int)
    case window(Int)
    case room(Int)
    case outdoors(Int)

    var id: Self { self }
}

/// A `SheetPlan` as it lies on the paper: turned as `HomeDrawing` turns it, and with everything one can press on. The numbers are
/// the plan's own, so what is pressed here is changed there.
nonisolated struct SheetOnPage: Equatable {
    /// The walls that somebody has seen or said something about. Its edges are wide enough for what lies outside.
    let home: HomeModel
    /// The rest. They are dashed.
    let unseen: [(wall: Int, from: PlanPoint, to: PlanPoint)]
    /// Those that somebody has said something about, for the answer to be changed.
    let answered: [(wall: Int, from: PlanPoint, to: PlanPoint)]
    let outdoors: [Outside]
    /// The floor's other parts, when it was not found as one. The first is the home's own.
    let floors: [[PlanPoint]]
    /// The doors and windows that lead out of the home where there is room for a balcony.
    let ways: [(target: SheetTarget, from: PlanPoint, to: PlanPoint)]

    nonisolated struct Edge: Equatable {
        var from: PlanPoint
        var to: PlanPoint
    }

    /// A balcony or a terrace, where it lies on the page.
    nonisolated struct Outside: Equatable {
        var there: Outdoors
        /// Along its sides, where there is an edge to draw. Against the home it is the home's own wall that is seen.
        var edges: [Edge]
        /// The sides that can be pulled.
        var loose: [Int]
        /// Where its name stands.
        var name: PlanPoint

        /// What lies against the home does not depend on how it lies, so it is asked of the plan itself.
        fileprivate init(_ plan: Outdoors, as there: Outdoors, in sheet: SheetPlan, _ doors: [HomeModel.Door]) {
            self.there = there
            name = Self.name(in: there, clearOf: doors)
            loose = sheet.looseSides(of: plan)
            edges = plan.outline.indices.flatMap { side in
                let (from, to) = there.side(side), along = (to - from).unit
                return sheet.looseStretches(of: plan, side: side).map { Edge(from: from + along * $0.from, to: from + along * $0.to) }
            }
        }

        /// In the middle, or past a door that opens where the middle is.
        private static func name(in there: Outdoors, clearOf doors: [HomeModel.Door]) -> PlanPoint {
            /// Metres from a place inside it to where it ends.
            func far(_ from: PlanPoint, _ way: PlanPoint) -> Double {
                (1...60).map { Double($0) * 0.1 }.first { !there.outline.surrounds(from + way * $0) } ?? 6
            }
            var place = there.middle
            if !there.outline.surrounds(place), let long = there.outline.indices.max(by: { there.length(of: $0) < there.length(of: $1) }) {
                // It goes round a corner, and its middle is in the home.
                let (from, to) = there.side(long), start = (from + to) * 0.5 + there.out(from: long) * -0.05
                place = start + there.out(from: long) * (far(start, there.out(from: long) * -1) / -2)
            }
            for door in doors where there.outline.surrounds(door.open) {
                let out = (door.open - door.hinge).unit, swing = (door.open - door.hinge).length
                guard abs(((door.hinge + door.closed) * 0.5 - place).cross(out)) < 1.5 else { continue }
                let end = (place - door.hinge).dot(out) + far(place, out)
                if end - swing > 0.35 { place = place + out * ((swing + end) / 2 - (place - door.hinge).dot(out)) }
            }
            return place
        }

        /// The side nearest to a finger.
        func side(near point: PlanPoint, within reach: Double) -> Int? {
            loose.map { ($0, point.distance(to: there.side($0).from, there.side($0).to).away) }.filter { $0.1 <= reach }.min { $0.1 < $1.1 }?.0
        }
    }

    /// One of them with a side pulled, before anything is changed in the plan.
    func pulled(_ index: Int, side: Int, to plan: Outdoors, in sheet: SheetPlan) -> Outside {
        let there = outdoors[index].there
        return Outside(plan, as: there.pulled(side, by: plan.reach(of: side) - there.reach(of: side)), in: sheet, home.doors)
    }

    static func == (one: SheetOnPage, other: SheetOnPage) -> Bool {
        one.home == other.home && one.outdoors == other.outdoors && one.unseen.map(\.wall) == other.unseen.map(\.wall)
            && one.answered.map(\.wall) == other.answered.map(\.wall) && one.floors == other.floors
    }

    init(_ sheet: SheetPlan) {
        let hidden = sheet.unseen.sorted()
        let seen = sheet.keeping { sheet.unseen.contains($0) ? [] : [(0, sheet.length(of: $0))] }
        let shapes = hidden.map { [sheet.scan.walls[$0].start, sheet.scan.walls[$0].end] } + sheet.outdoors.map(\.outline) + sheet.floors.dropFirst()
        let (page, placed) = SheetPlan.moved(seen.scan, with: shapes) { $0.squaredToThePage }
        unseen = zip(hidden, placed).map { ($0, $1[0], $1[1]) }
        answered = sheet.answered.sorted().map { wall in
            let there = page.walls[wall - hidden.count { $0 < wall }]
            return (wall, there.start, there.end)
        }
        var home = HomeModel(seen.scan)
        let doors = home.doors
        outdoors = zip(sheet.outdoors, placed.dropFirst(hidden.count)).map { plan, outline in
            Outside(plan, as: Outdoors(name: plan.name, outline: outline, isGlazed: plan.isGlazed), in: sheet, doors)
        }

        floors = Array(placed.dropFirst(hidden.count + sheet.outdoors.count))

        func way(_ opening: ScanPlan.Opening, _ target: SheetTarget) -> (SheetTarget, PlanPoint, PlanPoint) {
            let wall = page.walls[opening.wall], along = (wall.end - wall.start).unit
            return (target, wall.start + along * opening.offset, wall.start + along * (opening.offset + opening.width))
        }
        // Unseen walls have no doors, so there are as many here as there and in the same order.
        // One in an answered wall asks what the wall is, and a balcony is one of the answers.
        func leadsOut(_ opening: ScanPlan.Opening) -> Bool { !sheet.answered.contains(opening.wall) && sheet.hasOutside(opening) }
        ways = sheet.scan.doors.indices.filter { leadsOut(sheet.scan.doors[$0]) }.map { way(seen.scan.doors[$0], .door($0)) }
            + sheet.scan.windows.indices.filter { leadsOut(sheet.scan.windows[$0]) }.map { way(seen.scan.windows[$0], .window($0)) }

        let around = [home.low, home.high] + placed.joined() + (page.floor ?? [])
        home.low = PlanPoint(x: around.map(\.x).min()!, y: around.map(\.y).min()!)
        home.high = PlanPoint(x: around.map(\.x).max()!, y: around.map(\.y).max()!)
        self.home = home
    }

    /// A home with nothing outside it and nothing to ask about.
    init(home: HomeModel) { (self.home, unseen, answered, outdoors, floors, ways) = (home, [], [], [], [], []) }

    /// As it looks when nobody is to answer anything any more. A wall that nobody has seen is a wall there, as it is on the web.
    static func finished(_ sheet: SheetPlan) -> SheetOnPage {
        var sheet = sheet
        (sheet.unseen, sheet.answered) = ([], [])
        return SheetOnPage(sheet)
    }

    /// `reach` is half a finger, in metres.
    func target(at point: PlanPoint, within reach: Double) -> SheetTarget? {
        // What asks for an answer comes first, for the rest can wait.
        if let near = unseen.map({ ($0.wall, point.distance(to: $0.from, $0.to).away) }).filter({ $0.1 <= reach }).min(by: { $0.1 < $1.1 }) {
            return .unseen(near.0)
        }
        if let there = outdoors.firstIndex(where: { $0.there.outline.surrounds(point) }) { return .outdoors(there) }
        var near = answered.map { (SheetTarget.unseen($0.wall), point.distance(to: $0.from, $0.to).away) }
        near += ways.map { ($0.target, point.distance(to: $0.from, $0.to).away) }
        // A name is a little more than a point, but gives way for a door beside it.
        near += home.rooms.indices.map { (.room($0), max(0, (home.rooms[$0].center - point).length - reach * 0.4)) }
        return near.filter { $0.1 <= reach }.min { $0.1 < $1.1 }?.0
    }

    /// The way from the plan to the paper: the same as in `HomeDrawing` when the home lies down.
    nonisolated struct Placed {
        var middle: PlanPoint
        var scale: Double
        var center: PlanPoint

        init(low: PlanPoint, high: PlanPoint, wide: Double, tall: Double) {
            let size = high - low
            (middle, center) = ((low + high) * 0.5, PlanPoint(x: wide / 2, y: tall / 2))
            scale = min(wide / max(size.x, 0.5), tall / max(size.y, 0.5))
        }

        func onPaper(_ point: PlanPoint) -> PlanPoint { center + (point - middle) * scale }
        func inHome(_ place: PlanPoint) -> PlanPoint { middle + (place - center) * (1 / scale) }
    }
}

import Foundation

// Made-up houses, floor above floor, as RoomPlan would have measured them: metres, with the phone's height at the start as zero.

typealias P = PlanPoint
typealias Upright = ScannedHome.Upright

/// The same numbers every time.
struct Dice {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        let mixed = (state ^ (state >> 33)) &* 0xff51afd7ed558ccd
        return mixed ^ (mixed >> 33)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * unit() }
    mutating func hit(_ chance: Double) -> Bool { unit() < chance }
    mutating func gauss(_ spread: Double) -> Double { spread * (-2 * log(max(unit(), 1e-12))).squareRoot() * cos(2 * .pi * unit()) }
}

struct Box {
    var x, y, w, h: Double
    init(_ x: Double, _ y: Double, _ w: Double, _ h: Double) { (self.x, self.y, self.w, self.h) = (x, y, w, h) }
    var corners: [P] { [P(x: x, y: y), P(x: x + w, y: y), P(x: x + w, y: y + h), P(x: x, y: y + h)] }
    var middle: P { P(x: x + w / 2, y: y + h / 2) }
}

extension ScannedHome {
    static let nothing = ScannedHome(walls: [])

    /// Doors and windows are at a place along a side: 0 up, 1 right, 2 down, 3 left.
    mutating func room(_ box: Box, _ low: Double, _ high: Double, without: Set<Int> = [], doors: [Int: Double] = [:], windows: [Int: Double] = [:], name: String? = nil) {
        for side in 0..<4 where !without.contains(side) {
            let (from, to) = (box.corners[side], box.corners[(side + 1) % 4]), along = (to - from) * (1 / (to - from).length)
            walls.append(Upright(from: from, to: to, bottom: low, top: high))
            if let at = doors[side] { self.doors.append(Upright(from: from + along * (at - 0.45), to: from + along * (at + 0.45), bottom: low, top: low + 2, wall: walls.count - 1)) }
            if let at = windows[side] { self.windows.append(Upright(from: from + along * (at - 0.6), to: from + along * (at + 0.6), bottom: low + 0.9, top: low + 2.1, wall: walls.count - 1)) }
        }
        if let name { names.append(Name(label: name, center: box.middle, height: 0)) }
    }

    mutating func thing(_ category: String, _ box: Box, _ low: Double, _ high: Double) { objects.append(Thing(category: category, corners: box.corners, bottom: low, top: high)) }
    mutating func ground(_ box: Box, _ height: Double) { floors.append(Ground(outline: box.corners, height: height)) }

    static func + (one: ScannedHome, other: ScannedHome) -> ScannedHome {
        var home = one
        func moved(_ openings: [Upright]) -> [Upright] {
            openings.map { opening in
                var opening = opening
                opening.wall = opening.wall.map { $0 + one.walls.count }
                return opening
            }
        }
        home.walls += other.walls
        home.doors += moved(other.doors)
        home.windows += moved(other.windows)
        home.openings += moved(other.openings)
        home.objects += other.objects
        home.floors += other.floors
        home.names += other.names
        return home
    }

    private func each(_ change: (P) -> P, up: Double) -> ScannedHome {
        func moved(_ upright: Upright) -> Upright {
            var upright = upright
            (upright.from, upright.to) = (change(upright.from), change(upright.to))
            upright.bottom += up
            upright.top += up
            return upright
        }
        var home = self
        (home.walls, home.doors, home.windows, home.openings) = (walls.map(moved), doors.map(moved), windows.map(moved), openings.map(moved))
        home.objects = objects.map { Thing(category: $0.category, corners: $0.corners.map(change), bottom: $0.bottom + up, top: $0.top + up) }
        home.floors = floors.map { Ground(outline: $0.outline.map(change), height: $0.height + up) }
        home.names = names.map { Name(label: $0.label, center: change($0.center), height: $0.height + up) }
        return home
    }

    /// Scanned by somebody who stood here and held the phone that way.
    func held(_ degrees: Double, from place: P = P(x: 5, y: 2), low: Double = 0) -> ScannedHome {
        let (cos, sin) = (cos(degrees * .pi / 180), sin(degrees * .pi / 180))
        return each({ point in
            let point = point - place
            return P(x: point.x * cos - point.y * sin, y: point.x * sin + point.y * cos)
        }, up: -1.4 - low)
    }

    func noisy(_ spread: Double, _ dice: inout Dice) -> ScannedHome {
        var home = self
        for index in home.walls.indices {
            home.walls[index].from = home.walls[index].from + P(x: dice.gauss(spread), y: dice.gauss(spread))
            home.walls[index].to = home.walls[index].to + P(x: dice.gauss(spread), y: dice.gauss(spread))
        }
        return home
    }

    /// Everything on one sheet, whatever its height.
    var flat: ScanPlan { plan(Storeys.split(self, .whole).storeys[0]) }
    var plans: [ScanPlan] { Storeys.split(self).storeys.map(plan) }

    /// As RoomPlanExport does it.
    func plan(_ storey: Storey) -> ScanPlan {
        func openings(_ all: [Upright], _ places: [Int], _ kind: MeasuredOpening.Kind) -> [MeasuredOpening] {
            places.map { all[$0] }.map { MeasuredOpening(kind: kind, center: $0.middle, width: $0.length, direction: $0.to - $0.from) }
        }
        return ScanPlan(
            walls: storey.walls.map { walls[$0] }.map { MeasuredWall(center: $0.middle, direction: $0.to - $0.from, length: $0.length, thickness: nil) },
            openings: openings(doors, storey.doors, .door) + openings(windows, storey.windows, .window) + openings(self.openings, storey.openings, .opening),
            rooms: storey.names.map { .init(name: names[$0].label, center: names[$0].center) },
            objects: storey.objects.map { objects[$0] }.map { thing in
                let (wide, deep) = (thing.corners[1] - thing.corners[0], thing.corners[3] - thing.corners[0])
                return .init(category: thing.category, center: thing.center, width: wide.length, depth: deep.length, rotation: atan2(wide.y, wide.x) * 180 / .pi)
            },
            floor: storey.floors.first.map { floors[$0].outline }
        )
    }
}

/// A hall with the stairs, a kitchen, a bathroom and a living room.
func entranceFloor(_ low: Double = 0) -> ScannedHome {
    var home = ScannedHome.nothing
    home.room(Box(0, 0, 4, 4), low, low + 2.4, doors: [1: 2, 2: 3], windows: [0: 2], name: "kitchen")
    home.room(Box(4, 0, 3, 4), low, low + 2.4, doors: [0: 1, 2: 1.5], name: "unidentified")
    home.room(Box(7, 0, 2.5, 4), low, low + 2.4, doors: [3: 2], windows: [1: 1.2], name: "bathroom")
    home.room(Box(0, 4, 9.5, 4.5), low, low + 2.4, windows: [2: 3, 1: 2], name: "livingRoom")
    home.thing("stairs", Box(4.1, 0.2, 0.95, 2.8), low, low + 2.6)
    home.thing("stove", Box(0.2, 1, 0.6, 0.6), low, low + 0.9)
    home.thing("sofa", Box(2, 6, 2.2, 0.9), low, low + 0.8)
    home.thing("toilet", Box(8.8, 3, 0.4, 0.6), low, low + 0.8)
    return home
}

/// Three bedrooms, a bathroom and a landing, within the same outer walls.
func upperFloor(_ low: Double = 2.7) -> ScannedHome {
    var home = ScannedHome.nothing
    home.room(Box(0, 0, 4, 5), low, low + 2.4, doors: [1: 4.5], windows: [0: 2], name: "bedroom")
    home.room(Box(4, 0, 2.5, 8.5), low, low + 2.4, windows: [2: 1.2], name: "unidentified")
    home.room(Box(6.5, 0, 3, 3), low, low + 2.4, doors: [3: 1], windows: [0: 1.5], name: "bathroom")
    home.room(Box(6.5, 3, 3, 5.5), low, low + 2.4, doors: [3: 2], windows: [1: 2.5], name: "bedroom")
    home.room(Box(0, 5, 4, 3.5), low, low + 2.4, doors: [1: 1], windows: [3: 1.7], name: "bedroom")
    home.thing("bed", Box(1, 1, 1.6, 2), low, low + 0.6)
    home.thing("bed", Box(7, 5, 1.6, 2), low, low + 0.6)
    home.thing("toilet", Box(9, 1, 0.4, 0.6), low, low + 0.8)
    return home
}

/// A cellar under a part of the house.
func cellar(_ low: Double = -2.4) -> ScannedHome {
    var home = ScannedHome.nothing
    home.room(Box(0, 0, 4, 4), low, low + 2, doors: [1: 2], name: "unidentified")
    home.room(Box(4, 0, 3, 6), low, low + 2, doors: [3: 2], name: "unidentified")
    home.thing("washerDryer", Box(0.3, 0.3, 0.6, 0.6), low, low + 0.9)
    return home
}

/// Only what one sees at the foot of the stairs before one goes up them.
func hall(_ low: Double = 0) -> ScannedHome {
    var home = ScannedHome.nothing
    home.room(Box(4, 0, 3, 4), low, low + 2.4, doors: [0: 1, 2: 1.5], name: "unidentified")
    return home
}

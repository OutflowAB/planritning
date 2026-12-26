import Foundation

/// The rooms that the walls shut in, seen from above. RoomPlan says where a room has its middle but not which walls are its own,
/// and that is what one has to know to make one into a balcony.
nonisolated struct WalledRooms {
    /// A piece of a wall that bounds a room. The room lies on `aside` of the way from `from` to `to`.
    nonisolated struct Side: Equatable {
        var from: PlanPoint
        var to: PlanPoint
    }

    nonisolated struct Room: Equatable {
        var sides: [Side]
        var area: Double

        /// Without the corners where the wall only goes on.
        var outline: [PlanPoint] {
            let corners = sides.map(\.from)
            return corners.indices.filter { index in
                let (before, after) = (corners[(index + corners.count - 1) % corners.count], corners[(index + 1) % corners.count])
                return corners[index].distance(to: before, after).away > 0.03
            }.map { corners[$0] }
        }

        /// Metres across it, about, the narrow way.
        var width: Double { 2 * area / max(sides.reduce(0) { $0 + ($1.to - $1.from).length }, 0.01) }

        func holds(_ point: PlanPoint) -> Bool { sides.map(\.from).surrounds(point) }
    }

    /// Metres. A wall that ends this near another is counted as if it met it, for the scan leaves corners open.
    static let reach = 0.5
    /// Metres. Two corners this near each other are the same one.
    static let sameCorner = 0.03
    /// Square metres. Less is the space between two walls.
    static let leastArea = 1.0

    private(set) var rooms: [Room] = []

    /// The smallest that a point lies in.
    func room(around point: PlanPoint) -> Room? { rooms.filter { $0.holds(point) }.min { $0.area < $1.area } }

    init(_ walls: [ScanPlan.Wall]) {
        // Every wall a little longer than it is, cut where it meets the others. What then sticks out is taken off again.
        let lines = walls.compactMap { wall -> (from: PlanPoint, along: PlanPoint, length: Double)? in
            let run = wall.end - wall.start
            return run.length > 0.05 ? (wall.start - run.unit * Self.reach, run.unit, run.length + 2 * Self.reach) : nil
        }
        var corners: [PlanPoint] = []
        func corner(_ point: PlanPoint) -> Int {
            if let known = corners.firstIndex(where: { ($0 - point).length <= Self.sameCorner }) { return known }
            corners.append(point)
            return corners.count - 1
        }
        var ways: [Set<Int>] = []
        func join(_ one: Int, _ other: Int) {
            while ways.count < corners.count { ways.append([]) }
            guard one != other else { return }
            ways[one].insert(other)
            ways[other].insert(one)
        }
        for (index, line) in lines.enumerated() {
            var cuts = [0, line.length]
            for (there, other) in lines.enumerated() where there != index {
                let turn = line.along.cross(other.along), apart = other.from - line.from
                if abs(turn) > 0.02 {
                    let (here, on) = (apart.cross(other.along) / turn, apart.cross(line.along) / turn)
                    if here >= 0, here <= line.length, on >= 0, on <= other.length { cuts.append(here) }
                } else if abs(apart.cross(line.along)) <= Self.sameCorner {
                    let ends = [apart.dot(line.along), (apart + other.along * other.length).dot(line.along)]
                    cuts += ends.filter { $0 > 0 && $0 < line.length }
                }
            }
            let places = cuts.sorted().map { corner(line.from + line.along * $0) }
            for (one, other) in zip(places, places.dropFirst()) { join(one, other) }
        }

        var loose = corners.indices.filter { $0 < ways.count && ways[$0].count == 1 }
        while let end = loose.popLast() {
            guard let last = ways[end].first else { continue }
            ways[end] = []
            ways[last].remove(end)
            if ways[last].count == 1 { loose.append(last) }
        }

        // Round every room with a hand on the wall: at each corner the nearest way to the same side.
        let round = ways.enumerated().map { here, there in
            there.map { (to: $0, angle: atan2(corners[$0].y - corners[here].y, corners[$0].x - corners[here].x)) }
                .sorted { $0.angle < $1.angle }.map(\.to)
        }
        var walked: Set<[Int]> = []
        for start in round.indices {
            for first in round[start] where !walked.contains([start, first]) {
                var (here, next, sides, twice) = (start, first, [Side](), 0.0)
                while walked.insert([here, next]).inserted {
                    sides.append(Side(from: corners[here], to: corners[next]))
                    twice += corners[here].cross(corners[next])
                    let ways = round[next]
                    guard let back = ways.firstIndex(of: here) else { break }
                    (here, next) = (next, ways[(back + ways.count - 1) % ways.count])
                }
                // The walk round the outside of everything goes the other way, and comes out below zero.
                if twice > 0.2 { rooms.append(Room(sides: sides, area: twice / 2)) }
            }
        }
    }
}

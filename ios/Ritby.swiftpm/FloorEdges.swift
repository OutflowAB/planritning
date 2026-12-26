import Foundation

// Where the floor ends and nobody has seen a wall. Glass lets the LiDAR's light through, so a glass front often gives no wall at
// all, while the floor that ends at it is found. The same rule as the web's `fillWallsFromFloor` (lib/floorplan/scan-import.ts),
// number for number: what is dashed here is what the web would have put a wall on without asking.

nonisolated enum FloorEdges {
    /// Metres. A wall this close to the floor's edge stands on it.
    static let wallReach = 0.35
    /// Metres. What is shorter is a corner, or the scan's own noise. A hair under the web's 0.5, so that it never finds one more.
    static let shortest = 0.49
    /// Metres. Less is the scan's own noise also beside a gap.
    static let shortestSide = 0.1
    /// Degrees.
    static let sameDirection = 10.0
    /// Metres between two looks at whether the home goes on in another part of it.
    static let step = 0.1

    /// The stretches, in the order they come round the floors. `floors` are all the floor surfaces, also when they lie over each
    /// other: a home scanned in parts has one for each, and what one of them has got stands for the next.
    static func gaps(in floors: [[PlanPoint]], walls: [ScanPlan.Wall]) -> [ScanPlan.Wall] {
        let floors = floors.filter { $0.count > 2 }
        var gaps: [ScanPlan.Wall] = []
        for (place, floor) in floors.enumerated() {
            let standing = walls + gaps
            for (index, a) in floor.enumerated() {
                let run = floor[(index + 1) % floor.count] - a
                guard run.length >= shortest else { continue }
                let along = run * (1 / run.length)
                var taken: [(Double, Double)] = []
                let others = floors.indices.filter { $0 != place }.map { floors[$0] }
                taken += goesOn(from: a, along: along, length: run.length, own: floor, into: others)
                taken += standing.compactMap { stretch(of: $0, on: a, along: along, length: run.length) }
                for (from, to) in left(of: run.length, after: taken) {
                    gaps.append(.init(start: a + along * from, end: a + along * to))
                }
            }
        }
        return gaps
    }

    /// The short sides beside these gaps, as those of a shallow bay: too short to ask about, but a hole when they are left out.
    static func sides(beside gaps: [ScanPlan.Wall], of floors: [[PlanPoint]], walls: [ScanPlan.Wall]) -> [ScanPlan.Wall] {
        var ends = gaps.flatMap { [$0.start, $0.end] }, sides: [ScanPlan.Wall] = []
        guard !ends.isEmpty else { return [] }
        var short = floors.filter { $0.count > 2 }.flatMap { floor in
            floor.indices.map { ScanPlan.Wall(start: floor[$0], end: floor[($0 + 1) % floor.count]) }.filter { edge in
                let run = edge.end - edge.start, middle = (edge.start + edge.end) * 0.5
                guard run.length >= shortestSide, run.length < shortest else { return false }
                return goesOn(from: edge.start, along: run.unit, length: run.length, own: floor, into: floors.filter { $0 != floor }).isEmpty
                    // Nothing stands on it.
                    && !walls.contains { wall in
                        stretch(of: wall, on: edge.start, along: run.unit, length: run.length).map { $0.0...$0.1 ~= (middle - edge.start).dot(run.unit) } ?? false
                    }
            }
        }
        // From one to the next, for the side of a bay may itself have a corner.
        while let next = short.firstIndex(where: { edge in ends.contains { ($0 - edge.start).length < 0.05 || ($0 - edge.end).length < 0.05 } }) {
            let side = short.remove(at: next)
            sides.append(side)
            ends += [side.start, side.end]
        }
        return sides
    }

    /// Where along a line a wall stands on it, or nil when it does not.
    static func stretch(
        of wall: ScanPlan.Wall, on a: PlanPoint, along: PlanPoint, length: Double, within reach: Double = wallReach
    ) -> (Double, Double)? {
        let run = wall.end - wall.start
        guard run.length >= 0.01, abs(run.dot(along)) >= run.length * cos(sameDirection * .pi / 180) else { return nil }
        guard abs((wall.start - a).cross(along)) <= reach, abs((wall.end - a).cross(along)) <= reach else { return nil }
        let (one, other) = ((wall.start - a).dot(along), (wall.end - a).dot(along))
        let (from, to) = (max(0, min(one, other)), min(length, max(one, other)))
        return to > from ? (from, to) : nil
    }

    /// What is left of a line when some stretches of it are taken.
    static func left(of length: Double, after taken: [(Double, Double)], shortest: Double = shortest) -> [(Double, Double)] {
        var (left, reached): ([(Double, Double)], Double) = ([], 0)
        for (from, to) in taken.sorted(by: { $0.0 < $1.0 }) {
            if from - reached >= shortest { left.append((reached, from)) }
            reached = max(reached, to)
        }
        if length - reached >= shortest { left.append((reached, length)) }
        return left
    }

    /// The stretches of an edge that have another part's floor on their far side. A wall's thickness may lie between the two.
    private static func goesOn(
        from a: PlanPoint, along: PlanPoint, length: Double, own: [PlanPoint], into others: [[PlanPoint]]
    ) -> [(Double, Double)] {
        stride(from: 0, to: length, by: step).compactMap { from in
            let middle = a + along * (from + step / 2)
            // The far side is the one its own floor is not on.
            let far = own.surrounds(middle + along.aside * (step / 2)) ? -wallReach : wallReach
            return others.contains { $0.surrounds(middle + along.aside * far) } ? (from, min(length, from + step)) : nil
        }
    }
}

nonisolated extension PlanPoint {
    func cross(_ other: PlanPoint) -> Double { x * other.y - y * other.x }
    /// A quarter turn from it, to the right of somebody who walks that way on the plan.
    var aside: PlanPoint { PlanPoint(x: -y, y: x) }
    var unit: PlanPoint { length > 0 ? self * (1 / length) : self }

    /// To the nearest place on a line between two points, and how far along the line that is.
    func distance(to a: PlanPoint, _ b: PlanPoint) -> (away: Double, along: Double) {
        let run = b - a
        let along = run.length > 0 ? min(max((self - a).dot(run) / run.length, 0), run.length) : 0
        return ((self - (a + run.unit * along)).length, along)
    }
}

nonisolated extension [PlanPoint] {
    /// Whether a point lies inside, when they are the corners of a shape.
    func surrounds(_ point: PlanPoint) -> Bool {
        var isInside = false
        for index in indices {
            let (a, b) = (self[index], self[(index + 1) % count])
            if (a.y > point.y) != (b.y > point.y), point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x { isInside.toggle() }
        }
        return isInside
    }
}

import Foundation

// Balconies and terraces. RoomPlan knows of neither: whoever stays inside gets a door that leads nowhere, and whoever walks out
// gets one more room with walls round it.

extension Outdoors {
    nonisolated static let balcony = "Balkong", glazedBalcony = "Inglasad balkong", terrace = "Altan", glazedTerrace = "Inglasad altan"
    /// Those in the list of room names. The last only for a floor on the ground.
    nonisolated static func names(onTheGround: Bool) -> [String] { [balcony, glazedBalcony] + (onTheGround ? [terrace] : []) }
    nonisolated static func isOutdoors(_ name: String) -> Bool { [balcony, glazedBalcony, terrace, glazedTerrace].contains(name) }

    nonisolated var isTerrace: Bool { name == Self.terrace || name == Self.glazedTerrace }

    nonisolated static func name(isTerrace: Bool, isGlazed: Bool) -> String {
        switch (isTerrace, isGlazed) {
        case (false, false): balcony
        case (false, true): glazedBalcony
        case (true, false): terrace
        case (true, true): glazedTerrace
        }
    }

    nonisolated func being(isTerrace: Bool? = nil, isGlazed: Bool? = nil) -> Outdoors {
        var other = self
        other.isGlazed = isGlazed ?? self.isGlazed
        other.name = Self.name(isTerrace: isTerrace ?? self.isTerrace, isGlazed: other.isGlazed)
        return other
    }

    /// The middle of what it covers, which is where its name stands.
    nonisolated var middle: PlanPoint {
        var (sum, twice) = (PlanPoint(x: 0, y: 0), 0.0)
        for index in outline.indices {
            let (a, b) = (outline[index], outline[(index + 1) % outline.count])
            sum = sum + (a + b) * a.cross(b)
            twice += a.cross(b)
        }
        return abs(twice) > 1e-6 ? sum * (1 / (3 * twice)) : outline.first ?? sum
    }

    nonisolated func side(_ index: Int) -> (from: PlanPoint, to: PlanPoint) { (outline[index], outline[(index + 1) % outline.count]) }

    nonisolated func length(of index: Int) -> Double { (side(index).to - side(index).from).length }

    /// Straight out from a side.
    nonisolated func out(from side: Int) -> PlanPoint {
        let twice = outline.indices.reduce(0.0) { $0 + outline[$1].cross(outline[($1 + 1) % outline.count]) }
        let (from, to) = self.side(side)
        return (to - from).unit.aside * (twice > 0 ? -1 : 1)
    }

    /// How far out a side stands: the length of the side that leads to it. This is what one pulls, and what is written meanwhile.
    nonisolated func reach(of side: Int) -> Double {
        let (from, to) = self.side((side + outline.count - 1) % outline.count)
        return (to - from).length
    }

    /// With one side moved straight out, and those beside it made longer or shorter.
    nonisolated func pulled(_ side: Int, by distance: Double) -> Outdoors {
        guard outline.count > 2 else { return self }
        let (before, after) = ((side + outline.count - 1) % outline.count, (side + 1) % outline.count)
        let (from, to) = self.side(side), move = out(from: side) * distance
        /// Where the moved side meets one of those beside it.
        func meets(_ a: PlanPoint, _ b: PlanPoint) -> PlanPoint? {
            let turn = (to - from).unit.cross((b - a).unit)
            guard abs(turn) > 0.1 else { return nil }
            let along = (a - (from + move)).cross((b - a).unit) / turn
            return from + move + (to - from).unit * along
        }
        var other = self
        let (first, last) = (self.side(before), self.side(after))
        other.outline[side] = meets(first.from, first.to) ?? from + move
        other.outline[after] = meets(last.from, last.to) ?? to + move
        return other
    }
}

// MARK: - Outside a door or a window

extension SheetPlan {
    nonisolated enum Balcony {
        /// Metres. What a balcony is to begin with, before anybody has pulled its edge.
        static let widest = 4.0, depth = 1.6
        /// Metres. The largest that lies in between the home's own walls and fills the whole of that place from the start.
        static let widestRecess = 6.0, deepestRecess = 4.0
        /// Metres along the facade to another door that leads out to the same balcony, and past the last of them.
        static let nextDoor = 3.5, pastDoor = 0.4
        /// Metres. The same as the least one in the web's drawing tool (LEAST_BALCONY in lib/floorplan/balcony.ts).
        static let least = 0.5
        /// Metres. As far as an edge can be pulled.
        static let most = 15.0
        /// Metres. The measures one stops at when pulling.
        static let step = 0.1
    }

    /// Metres from the middle of a wall to where one is surely on one side of it.
    nonisolated static let beside = 0.4

    /// Whether a place is in the home. The floor says it, and the walls where no floor was found.
    nonisolated func isHome(_ point: PlanPoint) -> Bool {
        floors.contains { $0.surrounds(point) } || (floors.isEmpty && WalledRooms(scan.walls).rooms.contains { $0.area >= WalledRooms.leastArea && $0.holds(point) })
    }

    /// Straight out from the home through a wall, or nil when there is home on both sides, or a balcony already.
    nonisolated func outward(from wall: Int, at along: Double) -> PlanPoint? {
        let (start, end) = (scan.walls[wall].start, scan.walls[wall].end)
        let place = start + (end - start).unit * along
        let aside = (end - start).unit.aside
        let sides = [aside, aside * -1].filter { !isHome(place + $0 * Self.beside) }
        guard sides.count == 1, !outdoors.contains(where: { $0.outline.surrounds(place + sides[0] * Self.beside) }) else { return nil }
        return sides[0]
    }

    /// Whether the page is to offer "Balkong utanför" for a door or a window.
    nonisolated func hasOutside(_ opening: ScanPlan.Opening) -> Bool {
        scan.walls.indices.contains(opening.wall) && outdoors(outside: opening.wall, at: opening.offset + opening.width / 2, as: Outdoors.balcony) != nil
    }

    /// With a balcony, or a terrace, outside a door or a window.
    nonisolated func placing(_ name: String, outside opening: ScanPlan.Opening) -> SheetPlan? {
        outdoors(outside: opening.wall, at: opening.offset + opening.width / 2, as: name).map(adding)
    }

    /// With one more that lies outside, and that one last. Two that meet at a corner of the home are one that goes round it.
    nonisolated func adding(_ new: Outdoors) -> SheetPlan {
        var sheet = self
        for index in outdoors.indices {
            guard let round = goingRound(outdoors[index], new) else { continue }
            sheet.outdoors.remove(at: index)
            sheet.outdoors.append(round)
            return sheet
        }
        sheet.outdoors.append(new)
        return sheet
    }

    /// The two as one shape with six corners, when they lie on their own side each of a corner that sticks out.
    nonisolated private func goingRound(_ one: Outdoors, _ other: Outdoors) -> Outdoors? {
        guard one.name == other.name, one.outline.count == 4, other.outline.count == 4 else { return nil }
        func crossing(_ a: PlanPoint, _ along: PlanPoint, _ b: PlanPoint, _ way: PlanPoint) -> PlanPoint { a + along * ((b - a).cross(way) / along.cross(way)) }
        for here in 0..<4 {
            for there in 0..<4 where (one.outline[here] - other.outline[there]).length <= 0.6 {
                for (far, out) in [((here + 1) % 4, (here + 3) % 4), ((here + 3) % 4, (here + 1) % 4)] {
                    let along = (one.outline[far] - one.outline[here]).unit, away = (one.outline[out] - one.outline[here]).unit
                    // The other one goes from the corner the way that the first one does not.
                    guard let next = [(there + 1) % 4, (there + 3) % 4].first(where: { (other.outline[$0] - other.outline[there]).unit.dot(away) < -0.95 }) else { continue }
                    let way = (other.outline[next] - other.outline[there]).unit
                    let corner = crossing(one.outline[here], along, other.outline[there], way)
                    guard isHome(corner + (along + way) * Self.beside), !isHome(corner - (along + way) * Self.beside) else { continue }
                    let (oneEnd, otherEnd) = (one.outline[(here + 2) % 4], other.outline[(there + 2) % 4])
                    var round = one
                    round.outline = [one.outline[far], corner, other.outline[next], otherEnd, crossing(oneEnd, along, otherEnd, way), oneEnd]
                    round.isOfAnswer = one.isOfAnswer || other.isOfAnswer
                    return round
                }
            }
        }
        return nil
    }

    /// Outside a wall: round the place where one goes out, and past the next door when it leads to the same balcony. As wide as the
    /// facade between its corners, but no wider than a balcony usually is or than `wide`, and in between the home's own walls the whole
    /// place out to where they end. Nil when there is no room for one.
    nonisolated func outdoors(outside wall: Int, at middle: Double, as name: String, wide: Double = 0) -> Outdoors? {
        guard let out = outward(from: wall, at: middle) else { return nil }
        let start = scan.walls[wall].start, along = (scan.walls[wall].end - start).unit
        func place(_ point: PlanPoint) -> (along: Double, out: Double) { ((point - start).dot(along), (point - start).dot(out)) }

        // The facade may be several walls in a row, with the end of an inner wall between them.
        var (from, to) = (0.0, length(of: wall))
        var row = scan.walls.indices.filter { $0 != wall }.compactMap { index -> (Double, Double)? in
            let (a, b) = (place(scan.walls[index].start), place(scan.walls[index].end))
            guard abs(a.out) < 0.2, abs(b.out) < 0.2, abs(a.along - b.along) > 0.1 else { return nil }
            return (min(a.along, b.along), max(a.along, b.along))
        }
        while let next = row.firstIndex(where: { $0.0 <= to + 0.35 && $0.1 >= from - 0.35 }) {
            (from, to) = (min(from, row[next].0), max(to, row[next].1))
            row.remove(at: next)
        }

        // What stands out from it: another part of the house, or a balcony that is there already.
        let edges = scan.walls.map { ($0.start, $0.end) } + outdoors.flatMap { there in there.outline.indices.map { there.side($0) } }
        /// What is left between them, so far out.
        func between(outTo far: Double) -> (from: Double, to: Double, depth: Double) {
            var (from, to, depth) = (from, to, far)
            for (a, b) in edges {
                let (one, other) = (place(a), place(b))
                guard max(one.out, other.out) > 0.25, min(one.out, other.out) < far else { continue }
                // The part of it that stands beside the balcony.
                func at(_ out: Double) -> Double { one.along + (other.along - one.along) * (out - one.out) / (other.out - one.out) }
                let ends = [one, other].map { $0.out < 0.25 ? at(0.25) : $0.out > far ? at(far) : $0.along }
                let (first, last) = (ends.min()!, ends.max()!)
                if last <= middle { from = max(from, last) } else if first >= middle { to = min(to, first) } else { depth = min(depth, min(one.out, other.out)) }
            }
            return (from, to, depth)
        }
        var free = between(outTo: Balcony.depth)
        /// How far out the home's own wall goes at one end of it.
        func reach(at end: Double) -> Double {
            scan.walls.map { (place($0.start), place($0.end)) }
                .filter { abs($0.along - end) < 0.25 && abs($1.along - end) < 0.25 && min($0.out, $1.out) < 0.5 }.map { max($0.out, $1.out) }.max() ?? 0
        }
        let recess = min(reach(at: free.from), reach(at: free.to))
        let isRecess = recess >= Balcony.least && recess <= Balcony.deepestRecess && free.to - free.from <= Balcony.widestRecess
        if isRecess { free = between(outTo: recess) }
        let depth = free.depth
        (from, to) = (free.from, free.to)
        guard to - from >= Balcony.least, depth >= Balcony.least else { return nil }

        // From before the first door out to after the last one.
        let ways = scan.doors.compactMap { door -> (Double, Double)? in
            guard let ends = span(of: door).map({ [place($0.from), place($0.to)] }), ends.allSatisfy({ abs($0.out) < 0.2 }) else { return nil }
            let (one, other) = (min(ends[0].along, ends[1].along), max(ends[0].along, ends[1].along))
            guard abs((one + other) / 2 - middle) <= Balcony.nextDoor, one >= from - 0.1, other <= to + 0.1 else { return nil }
            guard let way = outward(from: door.wall, at: door.offset + door.width / 2), way.dot(out) > 0.9 else { return nil }
            return (one - Balcony.pastDoor, other + Balcony.pastDoor)
        }
        let first = max(from, ways.map(\.0).min() ?? middle), last = min(to, ways.map(\.1).max() ?? middle)
        let width = isRecess ? to - from : min(max(Balcony.widest, wide, last - first), to - from)
        let left = min(max(min(max(middle - width / 2, last - width), first), from), to - width)
        // It begins at the wall's outside. Where something stands in the way it ends there, and that was measured from its middle.
        let face = thickness(of: wall) / 2, far = depth < Balcony.depth || isRecess ? depth : face + depth
        let outline = [
            start + along * left + out * face, start + along * (left + width) + out * face,
            start + along * (left + width) + out * far, start + along * left + out * far,
        ]
        return Outdoors(name: name, outline: outline, isGlazed: name == Outdoors.glazedBalcony || name == Outdoors.glazedTerrace)
    }

    /// The sides that can be pulled: those that do not lie against the home.
    nonisolated func looseSides(of there: Outdoors) -> [Int] {
        there.outline.indices.filter { index in
            let (from, to) = there.side(index)
            return (to - from).length >= 0.3 && looseStretches(of: there, side: index).reduce(0) { $0 + $1.to - $1.from } > (to - from).length / 2
        }
    }

    /// Where along a side there is an edge to draw. Against the home it is the home's own wall that is seen.
    nonisolated func looseStretches(of there: Outdoors, side: Int) -> [(from: Double, to: Double)] {
        let (from, to) = there.side(side), length = (to - from).length
        let taken = scan.walls.compactMap { FloorEdges.stretch(of: $0, on: from, along: (to - from).unit, length: length, within: 0.27) }
        return FloorEdges.left(of: length, after: taken, shortest: 0.1).map { ($0.0, $0.1) }
    }

    /// With a side pulled to where the finger is: even decimetres, never into the home, and never so small that it is nothing.
    nonisolated func pulling(_ index: Int, side: Int, by distance: Double) -> Outdoors {
        let there = outdoors[index], reach = there.reach(of: side)
        let wanted = min(max(((reach + distance) / Balcony.step).rounded() * Balcony.step, Balcony.least), max(Balcony.most, reach))
        var move = wanted - reach
        while move > 0 {
            let pulled = there.pulled(side, by: move)
            if !isInTheWay(of: pulled, besides: index) { return pulled }
            move -= Balcony.step
        }
        return move < 0 && wanted < reach ? there.pulled(side, by: move) : there
    }

    nonisolated private func isInTheWay(of there: Outdoors, besides index: Int) -> Bool {
        let others = outdoors.enumerated().filter { $0.offset != index }.flatMap { other in other.element.outline.indices.map { other.element.side($0) } }
        return (scan.walls.map { ($0.start, $0.end) } + others).contains { from, to in
            let pieces = max(1, Int((to - from).length / 0.2))
            return (0...pieces).contains { piece in
                let point = from + (to - from) * (Double(piece) / Double(pieces))
                return there.outline.surrounds(point) && there.outline.indices.allSatisfy { point.distance(to: there.side($0).from, there.side($0).to).away > 0.2 }
            }
        }
    }

    /// The walls that have a door out to it.
    nonisolated func doors(outTo there: Outdoors) -> [Int] {
        let walls = scan.doors.filter { door in
            guard let (from, to) = span(of: door) else { return false }
            let middle = (from + to) * 0.5
            return there.outline.indices.contains { index in
                let side = there.side(index)
                return abs((side.to - side.from).unit.cross((to - from).unit)) < 0.2 && middle.distance(to: side.from, side.to).away <= 0.35
            }
        }.map(\.wall)
        return Set(walls).sorted()
    }

    nonisolated func changing(_ index: Int, to there: Outdoors) -> SheetPlan {
        var sheet = self
        sheet.outdoors[index] = there
        return sheet
    }

    nonisolated func removingOutdoors(_ index: Int) -> SheetPlan {
        var sheet = self
        sheet.outdoors.remove(at: index)
        return sheet
    }
}

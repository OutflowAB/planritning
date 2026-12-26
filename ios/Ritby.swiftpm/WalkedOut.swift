import Foundation

// A balcony somebody walked out on while scanning is a room with walls round it. Called a balcony it is one: its own walls go, the
// walls it shares with the home stay, and the floor ends where the home does.

extension SheetPlan {
    nonisolated enum Away {
        /// Metres past a wall within which a room on the other side of it is found. A thick wall is 0.4.
        static let throughWall = 0.5
        /// Metres. A stretch this short that says something else than both its neighbours is a corner.
        static let shortest = 0.4
        /// Square metres. A balcony is not larger. More is a home whose walls did not come with.
        static let largest = 60.0
    }

    /// What has been chosen in the list of room names. A balcony or a terrace takes the room's own walls away, and is then no room.
    ///
    /// When it does not, the room has only got its new name (`rooms.count` is the same): no wall was found between it and the home,
    /// so nobody can say where it begins.
    nonisolated func naming(_ room: Int, _ name: String) -> SheetPlan {
        guard scan.rooms.indices.contains(room) else { return self }
        if Outdoors.isOutdoors(name), let out = placedOutdoors(around: scan.rooms[room].center, as: name) { return out }
        var sheet = self
        sheet.scan.rooms[room].name = name
        return sheet
    }

    /// The room around a place as a balcony or a terrace. Nil when it cannot be told from the home.
    nonisolated func placedOutdoors(around point: PlanPoint, as name: String) -> SheetPlan? {
        guard let (parted, whole) = apart(around: point) else { return nil }
        let sheet = parted.withOneWall(towards: whole)
        guard let room = WalledRooms(sheet.scan.walls).room(around: point) else { return nil }
        let round = sheet.stretches(of: room)
        // A balcony has the home on some side and nothing on another.
        guard round.contains(where: \.isOwn), !round.allSatisfy(\.isOwn) else { return nil }
        var out = sheet.without(room, around: point, taking: round.filter(\.isOwn), cuttingAt: Self.shared(round))
        out.outdoors.append(Outdoors(name: name, outline: room.outline, isGlazed: name == Outdoors.glazedBalcony || name == Outdoors.glazedTerrace))
        return out
    }

    // MARK: Which room it is

    /// The walls round a place, when there is one room in them and no more.
    nonisolated private func walled(around point: PlanPoint) -> WalledRooms.Room? {
        guard let room = WalledRooms(scan.walls).room(around: point), room.area <= Away.largest else { return nil }
        return others(than: point, in: room).isEmpty ? room : nil
    }

    nonisolated private func others(than point: PlanPoint, in room: WalledRooms.Room) -> [PlanPoint] {
        scan.rooms.map(\.center).filter { ($0 - point).length > 0.3 && room.holds($0) }
    }

    /// The walls round a place, with one more where a glass front to the home was never seen.
    nonisolated private func apart(around point: PlanPoint) -> (SheetPlan, WalledRooms.Room)? {
        if let room = walled(around: point) { return (self, room) }
        guard let room = WalledRooms(scan.walls).room(around: point) else { return nil }
        let others = others(than: point, in: room)
        guard let (from, to) = front(between: point, and: others, in: room) else { return nil }
        var sheet = self
        let along = (to - from).unit, length = (to - from).length
        let taken = scan.walls.compactMap { FloorEdges.stretch(of: $0, on: from, along: along, length: length) }
        for (one, other) in FloorEdges.left(of: length, after: taken, shortest: 0.1) {
            sheet.unseen.insert(sheet.scan.walls.count)
            sheet.scan.walls.append(.init(start: from + along * one, end: from + along * other))
        }
        guard let own = WalledRooms(sheet.scan.walls).room(around: point), own.area <= Away.largest, !others.contains(where: own.holds) else { return nil }
        return (sheet, own)
    }

    /// A thick wall that was seen from both sides is two walls. The home's own is the one that stays, and what was found in the other
    /// and not in it is moved over.
    nonisolated private func withOneWall(towards room: WalledRooms.Room) -> SheetPlan {
        let outline = room.outline
        /// The home's wall behind one of the room's.
        func behind(_ index: Int) -> Int? {
            let wall = scan.walls[index], length = length(of: index), along = (wall.end - wall.start).unit, middle = (wall.start + wall.end) * 0.5
            guard outline.indices.contains(where: { middle.distance(to: outline[$0], outline[($0 + 1) % outline.count]).away <= 0.12 }) else { return nil }
            let out = room.holds(middle + along.aside * 0.15) ? along.aside * -1 : along.aside
            guard !room.holds(middle + out * 0.15) else { return nil }
            return scan.walls.indices.first { other in
                let there = scan.walls[other]
                guard other != index, [there.start, there.end].allSatisfy({ 0.15...Away.throughWall ~= ($0 - wall.start).dot(out) }) else { return false }
                return FloorEdges.stretch(of: there, on: wall.start, along: along, length: length, within: Away.throughWall).map { $0.1 - $0.0 >= length * 0.8 } ?? false
            }
        }
        var home: [Int: Int] = [:]
        for index in scan.walls.indices { home[index] = behind(index) }
        guard !home.isEmpty else { return self }
        let standing = scan.doors + scan.windows + scan.openings
        func moved(_ openings: [ScanPlan.Opening]) -> [ScanPlan.Opening] {
            openings.compactMap { opening in
                guard let there = home[opening.wall], let (from, to) = span(of: opening) else { return opening }
                let start = scan.walls[there].start, along = (scan.walls[there].end - start).unit
                let ends = [from, to].map { min(max(($0 - start).dot(along), 0), length(of: there)) }
                let (one, other) = (ends.min()!, ends.max()!)
                guard other - one > 0.2, !standing.contains(where: { $0.wall == there && $0.offset < other && $0.offset + $0.width > one }) else { return nil }
                return .init(wall: there, offset: one, width: other - one)
            }
        }
        var sheet = self
        (sheet.scan.doors, sheet.scan.windows, sheet.scan.openings) = (moved(scan.doors), moved(scan.windows), moved(scan.openings))
        sheet = sheet.keeping { home[$0] == nil ? [(0, length(of: $0))] : [] }
        return WalledRooms(sheet.scan.walls).room(around: Outdoors(name: "", outline: outline, isGlazed: false).middle) == nil ? self : sheet
    }

    /// The straight line that parts a balcony from the rooms it has run together with: from a corner where the home sticks out past
    /// it, or on from a piece of the facade that was seen. The one that cuts off the least.
    nonisolated private func front(
        between point: PlanPoint, and others: [PlanPoint], in room: WalledRooms.Room
    ) -> (PlanPoint, PlanPoint)? {
        let outline = room.outline
        var tries: [(PlanPoint, PlanPoint)] = []
        for index in outline.indices {
            let (before, here, after) = (outline[(index + outline.count - 1) % outline.count], outline[index], outline[(index + 1) % outline.count])
            guard (here - before).cross(after - here) < 0 else { continue }
            tries += [(here, (here - before).unit), (here, (here - after).unit)]
        }
        for wall in scan.walls {
            let middle = (wall.start + wall.end) * 0.5
            guard room.holds(middle), outline.indices.allSatisfy({ middle.distance(to: outline[$0], outline[($0 + 1) % outline.count]).away > 0.15 }) else { continue }
            tries.append((middle, (wall.end - wall.start).unit))
        }
        /// The first wall of the room one comes to.
        func hit(_ from: PlanPoint, _ way: PlanPoint) -> PlanPoint? {
            outline.indices.compactMap { index -> Double? in
                let a = outline[index], run = outline[(index + 1) % outline.count] - a
                let turn = way.cross(run)
                guard abs(turn) > 1e-6 else { return nil }
                let (far, on) = ((a - from).cross(run) / turn, (a - from).cross(way) / turn)
                return far > 0.05 && on >= -1e-6 && on <= 1 + 1e-6 ? far : nil
            }.min().map { from + way * $0 }
        }
        var best: (area: Double, from: PlanPoint, to: PlanPoint)?
        for (from, way) in tries {
            let isCorner = outline.contains(from)
            guard let to = hit(from, way), let begin = isCorner ? from : hit(from, way * -1) else { continue }
            guard let parts = Self.cut(outline, along: [begin, to]), let mine = [parts.0, parts.1].first(where: { $0.surrounds(point) }) else { continue }
            let area = polygonArea(mine)
            guard area >= WalledRooms.leastArea, area < best?.area ?? .infinity, !others.contains(where: mine.surrounds) else { continue }
            best = (area, begin, to)
        }
        return best.map { ($0.from, $0.to) }
    }

    // MARK: Which walls are its own

    /// A part of the way round a room, with the same on the other side all along it.
    nonisolated private struct Stretch {
        /// The corners it goes through.
        var line: [PlanPoint]
        /// The room on the other side, or nil when there is nothing.
        var beside: WalledRooms.Room?
        var isOwn: Bool { beside == nil }
    }

    nonisolated private func stretches(of room: WalledRooms.Room) -> [Stretch] {
        // What is no wider than a wall is the inside of one.
        let others = WalledRooms(scan.walls).rooms.filter { $0 != room && $0.area >= WalledRooms.leastArea && $0.width >= 0.45 }
        var steps: [(from: PlanPoint, to: PlanPoint, beside: Int?)] = []
        for side in room.sides {
            let run = side.to - side.from, count = max(1, Int((run.length / 0.2).rounded(.up)))
            for step in 0..<count {
                let (from, to) = (side.from + run * (Double(step) / Double(count)), side.from + run * (Double(step + 1) / Double(count)))
                let middle = (from + to) * 0.5
                let beside = [0.12, 0.3, Away.throughWall].lazy.compactMap { away in
                    others.firstIndex { $0.holds(middle - run.unit.aside * away) }
                }.first
                steps.append((from, to, beside))
            }
        }
        // Runs that are the same, round the room, beginning where one begins.
        guard let first = steps.indices.first(where: { steps[$0].beside != steps[($0 + steps.count - 1) % steps.count].beside }) else {
            let line = steps.map(\.from) + steps.prefix(1).map(\.from)
            return [Stretch(line: line, beside: steps.first?.beside.map { others[$0] })]
        }
        var runs: [(beside: Int?, line: [PlanPoint], length: Double)] = []
        for step in steps[first...] + steps[..<first] {
            if let last = runs.last, last.beside == step.beside {
                runs[runs.count - 1].line.append(step.to)
                runs[runs.count - 1].length += (step.to - step.from).length
            } else {
                runs.append((step.beside, [step.from, step.to], (step.to - step.from).length))
            }
        }
        while runs.count > 2, let short = runs.firstIndex(where: { $0.length < Away.shortest }) {
            // It goes to the one before it, and joins the one after when they are then the same.
            let (before, after) = ((short + runs.count - 1) % runs.count, (short + 1) % runs.count)
            runs[before].line += runs[short].line.dropFirst()
            runs[before].length += runs[short].length
            if before != after, runs[before].beside == runs[after].beside {
                runs[before].line += runs[after].line.dropFirst()
                runs[before].length += runs[after].length
                for index in [short, after].sorted(by: >) { runs.remove(at: index) }
            } else {
                runs.remove(at: short)
            }
        }
        return runs.map { run in Stretch(line: run.line, beside: run.beside.map { others[$0] }) }
    }

    /// The lines that part a room from the home. One that goes past several rooms is one line.
    nonisolated private static func shared(_ round: [Stretch]) -> [[PlanPoint]] {
        let first = round.indices.first { round[$0].isOwn } ?? 0
        var lines: [[PlanPoint]] = [], isOn = false
        for stretch in round[first...] + round[..<first] {
            defer { isOn = !stretch.isOwn }
            guard !stretch.isOwn else { continue }
            if isOn { lines[lines.count - 1] += stretch.line.dropFirst() } else { lines.append(stretch.line) }
        }
        return lines
    }

    /// Without a room's own walls and what stands inside it, and with the floor cut off at the walls it shares.
    nonisolated private func without(
        _ room: WalledRooms.Room, around point: PlanPoint, taking own: [Stretch], cuttingAt shared: [[PlanPoint]]
    ) -> SheetPlan {
        let gone = own.flatMap { zip($0.line, $0.line.dropFirst()) }
        let outline = room.outline
        var sheet = keeping { index in
            let wall = scan.walls[index], length = length(of: index), along = (wall.end - wall.start).unit
            let middle = (wall.start + wall.end) * 0.5
            let edge = outline.indices.map { middle.distance(to: outline[$0], outline[($0 + 1) % outline.count]).away }.min() ?? 0
            if room.holds(middle), edge > 0.15 { return [] }
            let taken = gone.compactMap { FloorEdges.stretch(of: .init(start: $0, end: $1), on: wall.start, along: along, length: length, within: 0.12) }
            return taken.isEmpty ? [(0, length)] : FloorEdges.left(of: length, after: taken, shortest: 0.3)
        }
        sheet.scan.rooms.removeAll { room.holds($0.center) }
        sheet.floors = floors.flatMap { Self.floor($0, without: room, around: point, along: shared) }
        // The only room's outline is the floor.
        if sheet.scan.rooms.count == 1, sheet.scan.rooms[0].outline != nil { sheet.scan.rooms[0].outline = sheet.floors.first }
        sheet.scan.floor = sheet.floors.first
        return sheet
    }

    /// What is left of a floor when a room is cut from it along the walls it shares with the home.
    nonisolated private static func floor(
        _ floor: [PlanPoint], without room: WalledRooms.Room, around point: PlanPoint, along shared: [[PlanPoint]]
    ) -> [[PlanPoint]] {
        // A surface of its own, as when the room was scanned by itself.
        let outline = room.outline
        if floor.allSatisfy({ corner in
            outline.surrounds(corner) || outline.indices.contains { corner.distance(to: outline[$0], outline[($0 + 1) % outline.count]).away < 0.4 }
        }) { return [] }
        guard floor.surrounds(point) else { return [floor] }
        var (rest, home) = (floor, [[PlanPoint]]())
        for line in shared {
            guard let (one, other) = cut(rest, along: line) else { continue }
            let isFirst = one.surrounds(point)
            home.append(isFirst ? other : one)
            rest = isFirst ? one : other
        }
        return home.isEmpty ? [floor] : home.filter { polygonArea($0) >= 0.5 }
    }

    /// A shape in two, along a line from one place on its edge to another. The line's ends may lie a little beside the edge.
    nonisolated static func cut(_ shape: [PlanPoint], along line: [PlanPoint]) -> ([PlanPoint], [PlanPoint])? {
        func nearest(_ point: PlanPoint) -> (side: Int, along: Double, place: PlanPoint, away: Double) {
            shape.indices.map { side in
                let (a, b) = (shape[side], shape[(side + 1) % shape.count])
                let (away, along) = point.distance(to: a, b)
                return (side, along, a + (b - a).unit * along, away)
            }.min { $0.away < $1.away }!
        }
        guard shape.count > 2, let first = line.first, let last = line.last else { return nil }
        let (begin, end) = (nearest(first), nearest(last))
        guard begin.away < 1, end.away < 1, (begin.place - end.place).length > 0.2 else { return nil }
        /// The corners one passes on the way round from one place on the edge to another.
        func round(_ from: (side: Int, along: Double, place: PlanPoint, away: Double), _ to: (side: Int, along: Double, place: PlanPoint, away: Double)) -> [PlanPoint] {
            var corners = [from.place]
            var side = from.side
            if !(from.side == to.side && to.along > from.along) {
                repeat {
                    side = (side + 1) % shape.count
                    corners.append(shape[side])
                } while side != to.side
            }
            return corners + [to.place]
        }
        let within = Array(line.dropFirst().dropLast())
        func tidy(_ shape: [PlanPoint]) -> [PlanPoint] {
            var tidy: [PlanPoint] = []
            for corner in shape where tidy.last.map({ ($0 - corner).length > 0.02 }) ?? true { tidy.append(corner) }
            if tidy.count > 1, (tidy[0] - tidy[tidy.count - 1]).length <= 0.02 { tidy.removeLast() }
            // Where the edge only goes on.
            return tidy.indices.filter { index in
                let (before, after) = (tidy[(index + tidy.count - 1) % tidy.count], tidy[(index + 1) % tidy.count])
                return tidy[index].distance(to: before, after).away > 0.005
            }.map { tidy[$0] }
        }
        return (tidy(round(begin, end) + within.reversed()), tidy(round(end, begin) + within))
    }
}

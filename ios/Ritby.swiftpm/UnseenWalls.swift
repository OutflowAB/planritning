import Foundation

/// The four that stand under "Vad är det här?", for a stretch of the floor's edge where the scan found no wall.
nonisolated enum UnseenAnswer: String, CaseIterable, Identifiable {
    case window, wall, open, balcony

    var id: Self { self }
    var words: String {
        switch self {
        case .window: "Fönster"
        case .wall: "Vägg"
        case .open: "Öppet"
        case .balcony: "Balkong"
        }
    }
}

extension SheetPlan {
    nonisolated enum Door {
        /// Metres. An ordinary balcony door.
        static let width = 0.9
        /// Metres. A window narrower than this beside the door is no window.
        static let leastWindow = 0.3
    }

    /// Metres along the facade from the unseen stretch to a door or a window that says something about it.
    nonisolated static let besideIt = 2.0
    /// Metres from a balcony's outer edge in to the home's wall.
    nonisolated static let balconyDepths = 0.7...3.2

    /// What has been answered about an unseen wall. Another answer about the same wall takes the first one's place.
    ///
    /// The wall always stays, also when it is open: a wall with an opening over all of it is drawn as nothing, while a floor's edge
    /// without a wall is closed by the web.
    nonisolated func answering(_ wall: Int, _ answer: UnseenAnswer) -> SheetPlan {
        guard unseen.contains(wall) else {
            guard answered.contains(wall) else { return self }
            return self.answer(to: wall) == answer ? self : unanswered(wall).answering(wall, answer)
        }
        var sheet = self
        let length = length(of: wall)
        sheet.unseen.remove(wall)
        sheet.answered.insert(wall)
        switch answer {
        case .wall: break
        case .window: sheet.scan.windows.append(.init(wall: wall, offset: 0, width: length))
        case .open: sheet.scan.openings.append(.init(wall: wall, offset: 0, width: length))
        case .balcony:
            // Somebody has walked out there, and this is the balcony's own edge.
            if let there = walkedOut(to: wall) {
                if let placed = placedOutdoors(around: there.place, as: Outdoors.balcony) { return placed }
                // One more balcony outside the first would be wrong.
                if there.isShutIn { return self }
            }
            guard let out = toBalcony(from: wall) ?? outward(from: wall, at: length / 2) else { break }
            var there = outdoors.first { $0.outline.surrounds((scan.walls[wall].start + scan.walls[wall].end) * 0.5 + out * Self.beside) }
            // As wide as the glass itself when that is wider than a balcony usually is: this is what one goes out through.
            if there == nil, var balcony = outdoors(outside: wall, at: length / 2, as: Outdoors.balcony, wide: length) {
                balcony.isOfAnswer = true
                there = balcony
                sheet = sheet.adding(balcony)
            }
            // Turned so that the door swings out: it is drawn to the left of the way the wall goes.
            if (scan.walls[wall].end - scan.walls[wall].start).aside.dot(out) > 0 {
                (sheet.scan.walls[wall].start, sheet.scan.walls[wall].end) = (scan.walls[wall].end, scan.walls[wall].start)
            }
            let door = min(Door.width, length), start = sheet.scan.walls[wall].start, along = (sheet.scan.walls[wall].end - start).unit
            // At one end of the glass, or in the middle of it when another balcony lies outside both ends.
            let offset = [0, length - door].first { offset in
                there?.outline.surrounds(start + along * (offset + door / 2) + out * Self.beside) ?? true
            } ?? (length - door) / 2
            sheet.scan.doors.append(.init(wall: wall, offset: offset, width: door))
            for (from, to) in [(0, offset), (offset + door, length)] where to - from >= Door.leastWindow {
                sheet.scan.windows.append(.init(wall: wall, offset: from, width: to - from))
            }
        }
        return sheet
    }

    /// As it was before anybody said what this wall is. What stands in it came with the answer, for the scan found nothing there.
    nonisolated private func unanswered(_ wall: Int) -> SheetPlan {
        var sheet = self
        let gone = outdoors.filter { $0.isOfAnswer && doors(outTo: $0).contains(wall) }
        sheet.outdoors.removeAll(where: gone.contains)
        sheet.scan.doors.removeAll { $0.wall == wall }
        sheet.scan.windows.removeAll { $0.wall == wall }
        sheet.scan.openings.removeAll { $0.wall == wall }
        sheet.answered.remove(wall)
        sheet.unseen.insert(wall)
        // One that went round the corner to another door is still there outside that one.
        for there in gone {
            guard let door = sheet.scan.doors.first(where: { door in door.wall != wall && doors(outTo: there).contains(door.wall) && sheet.hasOutside(door) }) else { continue }
            guard var rest = sheet.outdoors(outside: door.wall, at: door.offset + door.width / 2, as: there.name) else { continue }
            rest.isOfAnswer = sheet.answered.contains(door.wall)
            sheet.outdoors.append(rest)
        }
        return sheet
    }

    /// What has been said about it, or nil when nobody has said anything.
    nonisolated func answer(to wall: Int) -> UnseenAnswer? {
        guard answered.contains(wall) else { return nil }
        if scan.doors.contains(where: { $0.wall == wall }) { return .balcony }
        if scan.windows.contains(where: { $0.wall == wall }) { return .window }
        return scan.openings.contains { $0.wall == wall } ? .open : .wall
    }

    /// The four with the likeliest first, and whether that one is more than a place in the row.
    nonisolated func answers(for wall: Int) -> (all: [UnseenAnswer], likely: UnseenAnswer?) {
        let likely = likely(for: wall)
        return (UnseenAnswer.allCases.filter { $0 == likely } + UnseenAnswer.allCases.filter { $0 != likely }, likely)
    }

    /// What the scan did find beside it: a glass front is seldom missed as a whole.
    nonisolated private func likely(for wall: Int) -> UnseenAnswer? {
        if walkedOut(to: wall) != nil || toBalcony(from: wall) != nil { return .balcony }
        let (start, run) = (scan.walls[wall].start, scan.walls[wall].end - scan.walls[wall].start)
        func isBeside(_ opening: ScanPlan.Opening) -> Bool {
            guard opening.wall != wall, let (from, to) = span(of: opening) else { return false }
            guard abs((from - start).cross(run.unit)) <= FloorEdges.wallReach, abs((to - start).cross(run.unit)) <= FloorEdges.wallReach else { return false }
            let (one, other) = ((from - start).dot(run.unit), (to - start).dot(run.unit))
            return max(one, other) >= -Self.besideIt && min(one, other) <= run.length + Self.besideIt
        }
        if scan.doors.contains(where: isBeside) { return .balcony }
        return scan.windows.contains(where: isBeside) ? .window : nil
    }

    /// The home's own wall, with a door or glass in it, that lies a balcony's depth inside this edge.
    nonisolated private func homeWall(inside edge: Int) -> Int? {
        guard let out = outward(from: edge, at: length(of: edge) / 2) else { return nil }
        let wall = scan.walls[edge], length = length(of: edge)
        let along = (wall.end - wall.start).unit
        return (scan.doors + scan.windows).first { opening in
            guard opening.wall != edge, let (from, to) = span(of: opening) else { return false }
            let middle = (from + to) * 0.5 - wall.start
            return abs((to - from).unit.cross(along)) < 0.2 && Self.balconyDepths.contains(-middle.dot(out))
                && middle.dot(along) > 0 && middle.dot(along) < length
                // The home goes on behind it. Else it is only the other side of the room.
                && isHome((from + to) * 0.5 - out * Self.beside)
        }?.wall
    }

    /// A place on the balcony that somebody has walked out on, when this edge is its front, and whether it has walls all round.
    ///
    /// A narrow bedroom has a wall with a door behind it too. But there is no window in that wall, and it is deeper than a balcony,
    /// its glass is in line with the rest of the facade, or the scan knows what it is.
    nonisolated private func walkedOut(to edge: Int) -> (place: PlanPoint, isShutIn: Bool)? {
        guard let home = homeWall(inside: edge), let inside = inside(of: edge) else { return nil }
        let facade = scan.walls[home], along = (facade.end - facade.start).unit
        let front = scan.walls[edge], length = length(of: edge)
        let hasGlass = scan.windows.contains { window in
            guard let (from, to) = span(of: window) else { return false }
            guard max(abs((from - facade.start).cross(along)), abs((to - facade.start).cross(along))) <= FloorEdges.wallReach else { return false }
            return 0...length ~= ((from + to) * 0.5 - front.start).dot((front.end - front.start).unit)
        }
        let depth = abs(((front.start + front.end) * 0.5 - facade.start).cross(along))
        guard hasGlass || (depth <= Self.narrow && !isInFacade(edge)) else { return nil }
        guard let room = WalledRooms(scan.walls).room(around: inside) else { return (inside, false) }
        let known = scan.rooms.filter { room.holds($0.center) }
        // Run together with the room inside it.
        guard known.count < 2 else { return (inside, false) }
        if !hasGlass, let only = known.first, only.name != Self.unnamed { return nil }
        guard !scan.objects.contains(where: { FloorEdges.indoors.contains($0.category) && room.holds($0.center) }) else { return nil }
        // Every door that it has leads home.
        let isOneWayIn = scan.doors.allSatisfy { door in
            guard let (from, to) = span(of: door) else { return true }
            let middle = (from + to) * 0.5, aside = (to - from).unit.aside * Self.beside
            guard room.holds(middle + aside) || room.holds(middle - aside) else { return true }
            return abs((middle - facade.start).cross(along)) <= FloorEdges.wallReach
        }
        return isOneWayIn ? (known.first?.center ?? inside, true) : nil
    }

    /// Metres. A room is deeper than this from its window to the wall behind.
    nonisolated private static let narrow = 2.2
    /// What the scan calls a room when it does not know what it is.
    nonisolated private static let unnamed = "Rum"

    /// Whether the home's outer wall goes on in line with an edge, on one side of it or the other.
    nonisolated private func isInFacade(_ edge: Int) -> Bool {
        let wall = scan.walls[edge], along = (wall.end - wall.start).unit, length = length(of: edge)
        return scan.walls.indices.contains { other in
            guard other != edge, !unseen.contains(other) else { return false }
            let there = scan.walls[other]
            return FloorEdges.stretch(of: there, on: wall.start - along * 1.0, along: along, length: length + 2) != nil
        }
    }

    /// Straight out from a wall that has a balcony on its other side already.
    nonisolated private func toBalcony(from wall: Int) -> PlanPoint? {
        let (start, end) = (scan.walls[wall].start, scan.walls[wall].end)
        let middle = (start + end) * 0.5, aside = (end - start).unit.aside
        return [aside, aside * -1].first { side in
            isHome(middle - side * Self.beside) && !isHome(middle + side * Self.beside)
                && outdoors.contains { $0.outline.surrounds(middle + side * Self.beside) }
        }
    }

    /// A place on the floor just inside an edge.
    nonisolated private func inside(of wall: Int) -> PlanPoint? {
        outward(from: wall, at: length(of: wall) / 2).map { (scan.walls[wall].start + scan.walls[wall].end) * 0.5 - $0 * Self.beside }
    }

    /// Where an opening begins and ends.
    nonisolated func span(of opening: ScanPlan.Opening) -> (from: PlanPoint, to: PlanPoint)? {
        guard scan.walls.indices.contains(opening.wall) else { return nil }
        let wall = scan.walls[opening.wall]
        let along = (wall.end - wall.start).unit
        return (wall.start + along * opening.offset, wall.start + along * (opening.offset + opening.width))
    }
}

import Foundation

/// What one likes to know before one leaves the home: how many rooms came with, about how large they are and how high the
/// ceiling is. A number is nil when the scan does not agree with itself, and is then not shown. The area is never called
/// boarea, which is measured in another way and has a meaning in law.
nonisolated struct HomeFacts: Equatable {
    /// As in "3 rum och kök". Nil when nobody has said what one of the rooms is.
    var rooms: Int?
    var hasKitchen = false
    /// Square metres of floor.
    var area: Double?
    /// Metres.
    var height: Double?

    /// What one lives and sleeps in is counted. The kitchen is said by itself, and a hall, a bathroom or a closet is no room in that sense.
    /// These are the names that RoomPlan gives and that one can choose on the sheet (`SheetQuestions`).
    static let counted: Set = ["Vardagsrum", "Sovrum", "Allrum", "Kontor"]
    static let notCounted: Set = [
        "Kök", "Hall", "Badrum", "WC", "Klk", "Matplats", "Tvätt", "Förråd", "Entré", "Balkong", "Inglasad balkong", "Altan", "Inglasad altan",
    ]

    // The limits, and where they come from. "Apple's rooms" are the eleven scanned rooms in Apple's sample "Merging multiple
    // scans into a single structure".

    /// Metres. Two walls this near each other in height have the same ceiling: Apple's rooms differ 0.08 m between them, and
    /// one of their hallways has two ceilings with 0.27 m between.
    static let sameHeight = 0.1
    /// So much of the walls, counted in metres along the floor, has to agree about the height. A bathroom with a lower ceiling
    /// may differ, a home with two ceilings may not.
    static let agreeingWalls = 0.75
    /// Metres of wall that a height rests on. Less than this is not a room.
    static let leastWalls = 4.0
    /// Metres. Lower or higher than this is a wall that was not seen to its end, or a stairwell.
    static let likelyHeights = 1.9...6.0
    /// Metres. A wall this near the floor's edge stands on that floor. The web uses the same measure (FLOOR_WALL_REACH in
    /// lib/floorplan/scan-import.ts), and in Apple's rooms every wall stands on the edge itself.
    static let besideTheFloor = 0.35
    /// So much of the walls has to stand on the floor. With the floor of one of Apple's rooms taken away it is 0.92 to 0.98.
    static let coveredWalls = 0.97
    /// So much, as a part of the area, may have walls all round it and no floor: a wardrobe or a shaft that nobody opened. In
    /// Apple's home it is 0.02, and with the smallest bathroom's floor taken away 0.05. That room is one the number lacks.
    static let bareInside = 0.03
    /// So much of the floor may lie outside all the walls. In Apple's rooms it is at most 0.03. More than this is a balcony that
    /// was seen through the glass, or a room in a mirror.
    static let floorOutside = 0.05
    /// Square metres. Below it something else than a floor was found.
    static let leastArea = 1.0

    init(rooms names: [String], area: Double?, height: Double?) {
        (self.area, self.height, hasKitchen) = (area, height, names.contains("Kök"))
        rooms = Self.counted.union(Self.notCounted).isSuperset(of: names) ? names.count(where: Self.counted.contains) : nil
    }

    /// `floors` are RoomPlan's floor surfaces seen from above, in the same coordinates as the plan. Without them the plan's own
    /// floor is used, for a scan that was finished another day. `heights` go with the walls the scanner saw.
    init(of plan: ScanPlan, floors: [[PlanPoint]]? = nil, heights: [WallHeight] = []) {
        self.init(
            rooms: plan.rooms.map(\.name), area: Self.area(of: floors ?? plan.floor.map { [$0] } ?? [], in: plan), height: Self.height(of: heights)
        )
    }

    nonisolated struct WallHeight: Equatable {
        /// Along the floor.
        var length: Double
        var height: Double
    }

    /// The height in the middle when the walls stand in order of height, a long wall counting for more than a short one.
    static func height(of walls: [WallHeight]) -> Double? {
        let walls = walls.filter { $0.length > 0 && $0.height.isFinite }.sorted { $0.height < $1.height }
        let all = walls.reduce(0) { $0 + $1.length }
        guard all >= leastWalls else { return nil }
        var reached = 0.0
        let middle = walls.first { wall in
            reached += wall.length
            return reached >= all / 2
        }!.height
        let agreeing = walls.filter { abs($0.height - middle) <= sameHeight }.reduce(0) { $0 + $1.length }
        return likelyHeights.contains(middle) && agreeing >= all * agreeingWalls ? middle : nil
    }

    /// The floors together, where two lie on each other counted once. Nil when they do not reach the whole home, which nobody
    /// would see on the number.
    static func area(of floors: [[PlanPoint]], in plan: ScanPlan) -> Double? {
        guard !floors.isEmpty, !plan.walls.isEmpty, floors.allSatisfy(isClean),
              plan.walls.allSatisfy({ isLikely($0.start) && isLikely($0.end) }) else { return nil }
        let area = joinedArea(of: floors)
        guard area >= leastArea else { return nil }
        func isBeside(_ point: PlanPoint) -> Bool { floors.contains { distance(from: point, to: $0) <= besideTheFloor } }
        // A room that was named but has no floor.
        guard plan.rooms.allSatisfy({ isBeside($0.center) }) else { return nil }
        var (covered, all) = (0.0, 0.0)
        for wall in plan.walls {
            let run = wall.end - wall.start
            let pieces = max(1, Int(run.length / 0.25))
            for piece in 0..<pieces {
                let place = wall.start + run * ((Double(piece) + 0.5) / Double(pieces))
                all += run.length / Double(pieces)
                if isBeside(place) { covered += run.length / Double(pieces) }
            }
        }
        guard covered >= all * coveredWalls, bareArea(of: floors, within: plan.walls) <= area * bareInside else { return nil }
        let round = around(plan.walls.flatMap { [$0.start, $0.end] })
        let outside = joinedArea(of: floors + [round]) - joinedArea(of: [round])
        return outside <= area * floorOutside ? area : nil
    }
}

// MARK: - In words

extension HomeFacts {
    /// "3 rum och kök, ca 62 m², takhöjd 2,4 m". What is not known is left out. Nil when nothing is.
    nonisolated var words: String? {
        let parts = [
            rooms.flatMap { $0 > 0 ? "\($0)\u{a0}rum\(hasKitchen ? " och\u{a0}kök" : "")" : nil },
            area.map(Self.words(forArea:)),
            height.map { "takhöjd \(Self.number($0, decimals: 1))\u{a0}m" },
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    // The number and its unit are never on two lines.
    nonisolated private static func words(forArea area: Double) -> String { "ca\u{a0}\(number(area, decimals: 0))\u{a0}m²" }

    nonisolated private static func number(_ number: Double, decimals: Int) -> String {
        number.formatted(.number.precision(.fractionLength(decimals)).locale(Locale(identifier: "sv_SE")))
    }
}

// MARK: - Floors seen from above

extension HomeFacts {
    /// The area that at least one of the floors covers. Rooms scanned twice, in two parts of the same home, are there once.
    nonisolated static func joinedArea(of floors: [[PlanPoint]]) -> Double {
        let floors = floors.filter { $0.allSatisfy(isLikely) }
        // Nearly always, and asked about once a second while the scan goes on.
        if floors.count == 1 { return polygonArea(floors[0]) }
        let heights = floors.joined().map(\.y)
        guard let low = heights.min(), let high = heights.max(), high > low else { return 0 }
        // In strips of about a centimetre, which is what a scan is good to.
        let strips = Int(((high - low) / 0.01).rounded(.up))
        let thick = (high - low) / Double(strips)
        var area = 0.0
        for strip in 0..<strips {
            let y = low + (Double(strip) + 0.5) * thick
            var reached = -Double.infinity
            for (from, to) in floors.flatMap({ inside($0, at: y) }).sorted(by: { $0.0 < $1.0 }) where to > reached {
                area += (to - max(from, reached)) * thick
                reached = to
            }
        }
        return area
    }

    /// Where a line across the page at `y` is inside the floor.
    nonisolated private static func inside(_ floor: [PlanPoint], at y: Double) -> [(Double, Double)] {
        let crossings = edges(of: floor).compactMap { a, b in
            (a.y > y) == (b.y > y) ? nil : a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y)
        }.sorted()
        return stride(from: 0, to: crossings.count - 1, by: 2).map { (crossings[$0], crossings[$0 + 1]) }
    }

    /// How much there is that the walls shut in and that no floor covers. The page is laid out in squares, the walls are drawn on
    /// it, and what cannot be reached from outside them is inside the home.
    nonisolated static func bareArea(of floors: [[PlanPoint]], within walls: [ScanPlan.Wall]) -> Double {
        let square = 0.1
        let ends = walls.flatMap { [$0.start, $0.end] }
        guard let left = ends.map(\.x).min(), let right = ends.map(\.x).max(), let low = ends.map(\.y).min(), let high = ends.map(\.y).max(),
              // Longer than any home, so something is wrong with it.
              right - left < 100, high - low < 100
        else { return .infinity }
        // Two empty squares outside the walls on every side.
        let (width, height) = (Int((right - left) / square) + 6, Int((high - low) / square) + 6)
        func place(_ point: PlanPoint) -> (x: Int, y: Int) { (Int((point.x - left) / square) + 2, Int((point.y - low) / square) + 2) }

        // 0 not seen, 1 wall, 2 outside.
        var squares = [UInt8](repeating: 0, count: width * height)
        for wall in walls {
            let run = wall.end - wall.start
            let steps = max(1, Int(run.length / (square / 2)))
            for step in 0...steps {
                let (x, y) = place(wall.start + run * (Double(step) / Double(steps)))
                // Three squares thick, so that walls which nearly meet are shut.
                for beside in max(0, y - 1)...min(height - 1, y + 1) {
                    for next in max(0, x - 1)...min(width - 1, x + 1) { squares[beside * width + next] = 1 }
                }
            }
        }
        var reached = [0]
        squares[0] = 2
        while let here = reached.popLast() {
            let (x, y) = (here % width, here / width)
            for (x, y) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where x >= 0 && x < width && y >= 0 && y < height {
                guard squares[y * width + x] == 0 else { continue }
                squares[y * width + x] = 2
                reached.append(y * width + x)
            }
        }
        var bare = 0
        for y in 0..<height {
            let covered = floors.flatMap { inside($0, at: low + (Double(y - 2) + 0.5) * square) }
            for x in 0..<width where squares[y * width + x] == 0 {
                let middle = left + (Double(x - 2) + 0.5) * square
                if !covered.contains(where: { $0.0 <= middle && middle <= $0.1 }) { bare += 1 }
            }
        }
        return Double(bare) * square * square
    }

    /// Zero inside the floor, and else the way to its nearest edge.
    nonisolated static func distance(from point: PlanPoint, to floor: [PlanPoint]) -> Double {
        if inside(floor, at: point.y).contains(where: { $0.0 <= point.x && point.x <= $0.1 }) { return 0 }
        return edges(of: floor).map { a, b in
            let run = b - a
            let along = run.length > 0 ? min(max((point - a).dot(run) / run.dot(run), 0), 1) : 0
            return (point - (a + run * along)).length
        }.min() ?? .infinity
    }

    /// As a string pulled tight round them all.
    nonisolated static func around(_ points: [PlanPoint]) -> [PlanPoint] {
        let points = points.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        func side(_ points: [PlanPoint]) -> ArraySlice<PlanPoint> {
            var side: [PlanPoint] = []
            for point in points {
                while side.count >= 2 {
                    let (a, b) = (side[side.count - 1] - side[side.count - 2], point - side[side.count - 2])
                    guard a.x * b.y - a.y * b.x <= 0 else { break }
                    side.removeLast()
                }
                side.append(point)
            }
            return side.dropLast()
        }
        return Array(side(points) + side(points.reversed()))
    }

    /// Three corners or more, and no edge that crosses another: only then does the area mean anything.
    nonisolated static func isClean(_ floor: [PlanPoint]) -> Bool {
        guard floor.count >= 3, floor.allSatisfy(isLikely) else { return false }
        func side(_ a: PlanPoint, _ b: PlanPoint, _ c: PlanPoint) -> Double { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
        let edges = edges(of: floor)
        for one in edges.indices {
            for other in edges.indices where other > one {
                let ((a, b), (c, d)) = (edges[one], edges[other])
                if side(a, b, c) * side(a, b, d) < 0, side(c, d, a) * side(c, d, b) < 0 { return false }
            }
        }
        return true
    }

    /// Within a kilometre from where the scan began. False also for what is not a number.
    nonisolated private static func isLikely(_ point: PlanPoint) -> Bool { abs(point.x) < 1000 && abs(point.y) < 1000 }

    nonisolated private static func edges(of floor: [PlanPoint]) -> [(PlanPoint, PlanPoint)] {
        floor.indices.map { (floor[$0], floor[($0 + 1) % floor.count]) }
    }
}

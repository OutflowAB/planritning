import Foundation

/// What lies outside the home's walls: a balcony, or a terrace. It never counts in the floor, and its own edges are not walls.
nonisolated struct Outdoors: Codable, Equatable {
    /// "Balkong", "Inglasad balkong", "Altan". The web takes at most 40 characters.
    var name: String
    var outline: [PlanPoint]
    var isGlazed: Bool
    /// It came with an answer about a wall, and goes when that answer is changed. Not in the file.
    var isOfAnswer = false

    private nonisolated enum CodingKeys: String, CodingKey { case name, outline, isGlazed }
}

/// A finished scan with what somebody has said about it: which walls nobody has seen, and what lies outside. The pages keep this
/// one from the moment the scan is done; `scan` is what everything else in the app takes.
///
/// Every change gives a new plan and leaves the old one as it was, so to undo is to put the old one back (`SheetSteps`).
nonisolated struct SheetPlan: Equatable {
    var scan: ScanPlan
    /// Numbers in `scan.walls`: they stand along the floor's edge where the scan found nothing, and nobody has said what is there.
    /// They go to the office as walls that nobody has seen, which is asked about in the drawing tool.
    var unseen: Set<Int>
    /// Those of them that somebody has said something about, for the answer to be changed as easily as it was given. Not in the file.
    var answered: Set<Int> = []
    var outdoors: [Outdoors]
    /// All the floor surfaces, without what lies outdoors. The area is counted on these.
    var floors: [[PlanPoint]]

    /// `floors` when RoomPlan gave more than one surface, else the plan's own is used.
    init(_ scan: ScanPlan, floors: [[PlanPoint]]? = nil) {
        // The same as the web takes: the floor, or the outline of the only room.
        self.floors = floors ?? (scan.floor ?? (scan.rooms.count == 1 ? scan.rooms[0].outline : nil)).map { [$0] } ?? []
        (self.scan, unseen, outdoors) = (scan, [], [])
        guard ScanParts.glass else { return }
        var gaps = FloorEdges.gaps(in: self.floors, walls: scan.walls)
        let rest = FloorEdges.unseenFloor(beyond: gaps, of: self.floors, in: scan)
        if !rest.isEmpty {
            self.floors += rest
            gaps = FloorEdges.gaps(in: self.floors, walls: scan.walls)
            // The only room's outline was that floor, and half a floor is not its area.
            if scan.rooms.count == 1 { self.scan.rooms[0].outline = nil }
        }
        self.scan.floor = self.floors.first
        self.scan.walls += gaps
        unseen = Set(scan.walls.count..<self.scan.walls.count)
        self.scan.walls += FloorEdges.sides(beside: gaps, of: self.floors, walls: scan.walls)
    }

    /// For the line under the sheet. Nil when there is nothing to ask about.
    var question: String? {
        switch unseen.count {
        case 0: nil
        case 1: "På ett ställe syntes ingen vägg. Tryck där det är streckat."
        default: "På \(unseen.count) ställen syntes ingen vägg. Tryck där det är streckat."
        }
    }
}

// MARK: - The file that goes to the office

/// The agreed format: `unseen` on a wall, and `outdoors` beside the rest. The last is there also when it is empty, for that is how the
/// web knows that somebody was asked, and that the scan is not from version 1.0. An older web does not look at them. It gets walls where
/// it would have put walls itself, and a floor that ends at the home's own walls. With several floors it gets no `floor`: one that
/// only knows of that would put a wall where the first one ends, in the middle of the home.
extension SheetPlan: nonisolated Codable {
    private nonisolated struct Written: Codable {
        nonisolated struct Wall: Codable {
            var start: PlanPoint
            var end: PlanPoint
            var thickness: Double?
            var unseen: Bool?
        }

        nonisolated struct Outside: Codable {
            var name: String
            var outline: [PlanPoint]
            var isGlazed: Bool
            /// The walls that have a door out to it.
            var doors: [Int]?
        }

        var version: Int
        var walls: [Wall]
        var doors, windows, openings: [ScanPlan.Opening]
        var rooms: [ScanPlan.Room]
        var objects: [ScanPlan.Object]
        var floor: [PlanPoint]?
        /// Only when there are several. The web then counts these instead of `floor`.
        var floors: [[PlanPoint]]?
        var outdoors: [Outside]?
    }

    nonisolated func encode(to encoder: any Encoder) throws {
        // With glass switched off the file is the one from before: the first surface and nothing of the others. A sheet that was joined
        // has no such surface.
        let isInParts = floors.count > 1 && (ScanParts.glass || scan.floor == nil)
        var rooms = scan.rooms
        // Nor the only room's outline, which it would take for the floor.
        if isInParts, rooms.count == 1 { rooms[0].outline = nil }
        try Written(
            version: scan.version,
            walls: scan.walls.enumerated().map {
                .init(start: $1.start, end: $1.end, thickness: $1.thickness, unseen: unseen.contains($0) ? true : nil)
            },
            doors: scan.doors, windows: scan.windows, openings: scan.openings, rooms: rooms, objects: scan.objects,
            floor: isInParts ? nil : scan.floor, floors: isInParts ? floors : nil,
            outdoors: ScanParts.glass ? outdoors.map {
                let doors = doors(outTo: $0)
                return .init(name: $0.name, outline: $0.outline, isGlazed: $0.isGlazed, doors: doors.isEmpty ? nil : doors)
            } : nil
        ).encode(to: encoder)
    }

    /// Reads its own file, and one from before anybody was asked. Nothing is looked for once more: what has been answered stays so.
    nonisolated init(from decoder: any Decoder) throws {
        let written = try Written(from: decoder)
        scan = ScanPlan(
            version: written.version, walls: written.walls.map { .init(start: $0.start, end: $0.end, thickness: $0.thickness) },
            doors: written.doors, windows: written.windows, openings: written.openings, rooms: written.rooms, objects: written.objects,
            floor: written.floor ?? written.floors?.first
        )
        unseen = Set(written.walls.indices.filter { written.walls[$0].unseen == true })
        outdoors = (written.outdoors ?? []).map { Outdoors(name: $0.name, outline: $0.outline, isGlazed: $0.isGlazed) }
        floors = written.floors ?? written.floor.map { [$0] } ?? []
    }

    /// As `ScanPlan.jsonData`, for `Sync.keep(scan:)` and for sharing by hand.
    nonisolated func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

// MARK: - Changing it

extension SheetPlan {
    nonisolated func length(of wall: Int) -> Double { (scan.walls[wall].end - scan.walls[wall].start).length }
    nonisolated func thickness(of wall: Int) -> Double { scan.walls[wall].thickness ?? HomeModel.usualThickness }

    /// Every wall cut down to what is left of it, or taken away when that is nothing. What stood in a piece that stays, stays there.
    nonisolated func keeping(_ left: (Int) -> [(Double, Double)]) -> SheetPlan {
        var sheet = self
        sheet.scan.walls = []
        (sheet.unseen, sheet.answered) = ([], [])
        /// Where the pieces of each wall came.
        var pieces: [[(from: Double, to: Double, place: Int)]] = []
        for (index, wall) in scan.walls.enumerated() {
            let along = (wall.end - wall.start).unit
            let kept = left(index)
            pieces.append(kept.map { from, to in
                sheet.scan.walls.append(.init(start: wall.start + along * from, end: wall.start + along * to, thickness: wall.thickness))
                if unseen.contains(index) { sheet.unseen.insert(sheet.scan.walls.count - 1) }
                if answered.contains(index) { sheet.answered.insert(sheet.scan.walls.count - 1) }
                return (from, to, sheet.scan.walls.count - 1)
            })
        }
        func moved(_ openings: [ScanPlan.Opening]) -> [ScanPlan.Opening] {
            openings.compactMap { opening in
                let middle = opening.offset + opening.width / 2
                guard pieces.indices.contains(opening.wall), let piece = pieces[opening.wall].first(where: { $0.from <= middle && middle <= $0.to })
                else { return nil }
                let (from, to) = (max(opening.offset, piece.from), min(opening.offset + opening.width, piece.to))
                return .init(wall: piece.place, offset: from - piece.from, width: to - from)
            }
        }
        (sheet.scan.doors, sheet.scan.windows, sheet.scan.openings) = (moved(scan.doors), moved(scan.windows), moved(scan.openings))
        return sheet
    }

    /// Without the walls that nobody has seen. They stand where this scan's own floor ends, and to another scan that is no wall.
    nonisolated var asScanned: SheetPlan { keeping { unseen.contains($0) ? [] : [(0, length(of: $0))] } }

    /// Moved by something that moves a ScanPlan, such as `squaredToThePage` or `FloorTurn.turned`, with what lies outdoors along.
    nonisolated func moved(_ move: (ScanPlan) -> ScanPlan) -> SheetPlan {
        var sheet = self
        let shapes: [[PlanPoint]]
        (sheet.scan, shapes) = Self.moved(scan, with: outdoors.map(\.outline) + floors, move)
        for index in outdoors.indices { sheet.outdoors[index].outline = shapes[index] }
        sheet.floors = Array(shapes.dropFirst(outdoors.count))
        return sheet
    }

    /// The shapes go along as rooms, for no room is made straight on the way.
    nonisolated static func moved(_ scan: ScanPlan, with shapes: [[PlanPoint]], _ move: (ScanPlan) -> ScanPlan) -> (ScanPlan, [[PlanPoint]]) {
        var scan = scan
        scan.rooms += shapes.map { .init(name: "", center: $0.first ?? PlanPoint(x: 0, y: 0), outline: $0) }
        scan = move(scan)
        let moved = scan.rooms.suffix(shapes.count).map { $0.outline ?? [] }
        scan.rooms.removeLast(shapes.count)
        return (scan, moved)
    }
}

/// The sheet as it is now, and as it has been.
nonisolated struct SheetSteps: Equatable {
    private(set) var now: SheetPlan
    private var before: [SheetPlan] = []

    init(_ plan: SheetPlan) { now = plan }

    var canUndo: Bool { !before.isEmpty }

    mutating func take(_ next: SheetPlan) {
        guard next != now else { return }
        before.append(now)
        now = next
    }

    /// Laid another way on the page, which is nothing to undo.
    mutating func lay(_ move: (SheetPlan) -> SheetPlan) { (now, before) = (move(now), before.map(move)) }

    mutating func undo() { if let last = before.popLast() { now = last } }
}

import Foundation

// A floor that was only seen some of the way. RoomPlan's floor may end in the middle of a room, where a scan was ended early or a
// sofa stood in the way, and there is no missing wall there: the home goes on to the walls beyond it. The same rule as the web's
// `insideHome` (lib/floorplan/half-floor.ts).

extension FloorEdges {
    /// Metres from a gap, or from a door, to where one is surely on its other side.
    nonisolated private static let beyond = 0.4
    /// What is never seen on a balcony through the glass, as tables and chairs may be.
    nonisolated static let indoors: Set = [
        "toilet", "bathtub", "sink", "stove", "oven", "dishwasher", "refrigerator", "washerDryer", "bed", "fireplace", "stairs", "television",
    ]

    /// The parts of the home that lie beyond these gaps in its floor, each as far as the walls round it. Only those that are surely
    /// home: a room was found there, something that stands indoors, or a door or window that leads out from it. A yard or a balcony
    /// with walls round it has none of them, and what lies between it and the home is asked about.
    nonisolated static func unseenFloor(beyond gaps: [ScanPlan.Wall], of floors: [[PlanPoint]], in scan: ScanPlan) -> [[PlanPoint]] {
        guard !gaps.isEmpty else { return [] }
        let rooms = WalledRooms(scan.walls + gaps)
        func isSeen(_ point: PlanPoint) -> Bool { floors.contains { $0.surrounds(point) } }
        var found: [WalledRooms.Room] = []
        for gap in gaps {
            let middle = (gap.start + gap.end) * 0.5, aside = (gap.end - gap.start).unit.aside * beyond
            for place in [middle + aside, middle - aside] where !isSeen(place) {
                guard let room = rooms.room(around: place), room.area >= WalledRooms.leastArea, !found.contains(room) else { continue }
                let holdsHome = scan.rooms.contains { room.holds($0.center) } || scan.objects.contains { indoors.contains($0.category) && room.holds($0.center) }
                // Glass between two pieces of a facade has a balcony beyond it, and that may have windows of its own.
                if holdsHome || (!isInFacade(gap, scan.walls) && leadsOut(room, scan, rooms, isSeen)) { found.append(room) }
            }
        }
        return found.map(\.outline)
    }

    /// Whether a wall that was seen goes on where the gap ends, in line with it.
    nonisolated private static func isInFacade(_ gap: ScanPlan.Wall, _ walls: [ScanPlan.Wall]) -> Bool {
        let along = (gap.end - gap.start).unit, length = (gap.end - gap.start).length
        return walls.contains { stretch(of: $0, on: gap.start - along * shortest, along: along, length: length + 2 * shortest) != nil }
    }

    nonisolated private static func leadsOut(_ room: WalledRooms.Room, _ scan: ScanPlan, _ rooms: WalledRooms, _ isSeen: (PlanPoint) -> Bool) -> Bool {
        (scan.doors + scan.windows).contains { opening in
            guard scan.walls.indices.contains(opening.wall) else { return false }
            let wall = scan.walls[opening.wall], along = (wall.end - wall.start).unit
            let middle = wall.start + along * (opening.offset + opening.width / 2), aside = along.aside * beyond
            return [aside, aside * -1].contains { room.holds(middle + $0) && !isSeen(middle - $0) && rooms.room(around: middle - $0) == nil }
        }
    }
}

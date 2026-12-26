import Foundation
import RoomPlan
import simd

/// A finished scan as one plan for each floor. Almost always there is one, and then the room is given back untouched.
///
/// It reads the whole scan once more, so make it off the main thread: `await Task.detached { ScannedStoreys(room) }.value`.
nonisolated struct ScannedStoreys: Sendable {
    /// One floor as a scan of its own, so that everything that takes a CapturedRoom takes it as it is.
    nonisolated struct Floor: Sendable {
        var room: CapturedRoom
        /// Metres from where the phone was when the scan began.
        var height: Double
        fileprivate var isPart: Bool

        /// As it was scanned. On the main actor only because `ScanPlan(capturedRoom:)` is.
        @MainActor var plan: ScanPlan {
            var plan = ScanPlan(capturedRoom: room)
            guard isPart else { return plan }
            // Of several rooms on several floors only one or none may have got a name. The floor's surface is not that room's.
            if room.sections.isEmpty { plan.rooms = [] }
            for index in plan.rooms.indices { plan.rooms[index].outline = nil }
            return plan
        }
    }

    /// The lowest first. Never empty.
    var floors: [Floor]
    /// Degrees clockwise that `plans` have been turned from how the phone was held.
    var turn: Double
    /// The one the phone stood on when the scan began. It gets the level that was to be scanned (`House.levels`).
    var began: Int
    /// What a person should look at, one line for each.
    var doubts: [StoreySplit.Doubt]
    /// For a button that cuts it the other way: `ScannedStoreys(room, .other)`. `.whole` puts everything back on one sheet.
    var hasOther: Bool

    init(_ room: CapturedRoom, _ cut: StoreySplit.Cut = .best) {
        let home = ScannedHome(room)
        let split = Storeys.split(home, ScanParts.floors ? cut : .whole)
        turn = FloorTurn.toThePage(home.walls.map { ($0.from, $0.to) })
        // Nothing is taken apart that does not have to be.
        let rooms = split.isSplit || split.storeys[0].walls.count < home.walls.count ? room.parts(split.storeys) : nil
        if let rooms {
            floors = zip(split.storeys, rooms).map { Floor(room: $1, height: $0.heights[0], isPart: split.isSplit) }
            (began, doubts, hasOther) = (split.began, split.doubts, split.hasOther)
        } else {
            floors = [Floor(room: room, height: split.storeys[0].heights[0], isPart: false)]
            // RoomPlan's own data did not let itself be taken apart. Everything is there, on one sheet, and that is said.
            (began, doubts, hasOther) = (0, split.isSplit ? [.anotherFloor] : split.doubts, !split.isSplit && split.hasOther)
        }
        // Nothing is offered that is switched off.
        hasOther = hasOther && ScanParts.floors
    }

    var isSplit: Bool { floors.count > 1 }

    /// What is kept, shown and sent, one for each floor. They lie along the page, and all are turned as much: the web turns each
    /// plan by its own walls, and two floors at 44 and 46 degrees would come out a quarter turn apart.
    @MainActor var plans: [ScanPlan] { floors.map { FloorTurn.turned($0.plan, by: turn) } }

    /// All that RoomPlan saw of each floor's ground, turned as `plans`. There may be several pieces, and a plan holds only one:
    /// `SheetPlan(scan.plans[0], floors: scan.surfaces[0])`.
    var surfaces: [[[PlanPoint]]] { floors.map { HomeFacts.floors(of: $0.room).map { FloorTurn.turned($0, by: turn) } } }

    /// For the line under each sheet.
    @MainActor var facts: [HomeFacts] { floors.map { HomeFacts(of: $0.room, as: $0.plan) } }
}

nonisolated extension ScannedHome {
    init(_ room: CapturedRoom) {
        let places = Dictionary(room.walls.enumerated().map { ($1.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        func upright(_ surface: CapturedRoom.Surface) -> Upright {
            let half = surface.transform.columns.0 * (surface.dimensions.x / 2)
            let middle = surface.transform.columns.3
            // A wall under a sloping ceiling has its shape in its corners, and is as high as the highest of them.
            let corners = surface.polygonCorners.map { (surface.transform * SIMD4<Float>($0, 1)).y }
            let up = abs(surface.transform.columns.1.y) * surface.dimensions.y / 2
            return Upright(
                from: (middle - half).fromAbove, to: (middle + half).fromAbove,
                bottom: Double(corners.min() ?? (middle.y - up)), top: Double(corners.max() ?? (middle.y + up)),
                wall: surface.parentIdentifier.flatMap { places[$0] }, story: surface.story
            )
        }
        self.init(
            walls: room.walls.map(upright), doors: room.doors.map(upright), windows: room.windows.map(upright), openings: room.openings.map(upright),
            objects: room.objects.map { object in
                let (x, z) = (object.transform.columns.0 * (object.dimensions.x / 2), object.transform.columns.2 * (object.dimensions.z / 2))
                let middle = object.transform.columns.3, up = Double(object.dimensions.y / 2)
                return Thing(
                    category: object.category.word, corners: [middle - x - z, middle + x - z, middle + x + z, middle - x + z].map(\.fromAbove),
                    bottom: Double(middle.y) - up, top: Double(middle.y) + up
                )
            },
            floors: room.floors.compactMap { floor in
                guard floor.polygonCorners.count > 2 else { return nil }
                return Ground(
                    outline: floor.polygonCorners.map { (floor.transform * SIMD4<Float>($0, 1)).fromAbove }, height: Double(floor.transform.columns.3.y)
                )
            },
            names: room.sections.map { section in
                Name(label: section.label.rawValue, center: SIMD4<Float>(section.center, 1).fromAbove, height: Double(section.center.y), story: section.story)
            }
        )
    }
}

private nonisolated extension SIMD4 where Scalar == Float {
    var fromAbove: PlanPoint { PlanPoint(x: Double(x), y: Double(z)) }
}

private nonisolated extension CapturedRoom.Object.Category {
    /// Those that `Storeys` asks about.
    var word: String {
        switch self {
        case .refrigerator: "refrigerator"
        case .stove: "stove"
        case .bed: "bed"
        case .sink: "sink"
        case .washerDryer: "washerDryer"
        case .toilet: "toilet"
        case .bathtub: "bathtub"
        case .oven: "oven"
        case .dishwasher: "dishwasher"
        case .table: "table"
        case .sofa: "sofa"
        case .chair: "chair"
        case .fireplace: "fireplace"
        case .television: "television"
        case .stairs: "stairs"
        default: "other"
        }
    }
}

private nonisolated extension CapturedRoom {
    /// A CapturedRoom cannot be made, only read. So its own JSON is written, and read back with a part of what is in it.
    func parts(_ storeys: [Storey]) -> [CapturedRoom]? {
        guard let data = try? JSONEncoder().encode(self), var whole = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        // Apple's own model of the whole home. It cannot be taken apart, and is the most of the file.
        let model = whole.removeValue(forKey: "coreModel")
        // A floor without a surface has no polygon in `ScannedHome`, so the places are counted among those that have.
        let grounds = floors.indices.filter { floors[$0].polygonCorners.count > 2 }

        func room(of storey: Storey) -> CapturedRoom? {
            var part = whole
            let lists = [
                ("walls", storey.walls, walls.count), ("doors", storey.doors, doors.count), ("windows", storey.windows, windows.count),
                ("openings", storey.openings, openings.count), ("objects", storey.objects, objects.count),
                ("floors", storey.floors.map { grounds[$0] }, floors.count), ("sections", storey.names, sections.count),
            ]
            for (key, places, count) in lists {
                guard count > 0 else { continue }
                guard let all = whole[key] as? [Any], all.count == count else { return nil }
                part[key] = places.map { all[$0] }
            }
            func read() -> CapturedRoom? {
                guard let data = try? JSONSerialization.data(withJSONObject: part) else { return nil }
                return try? JSONDecoder().decode(CapturedRoom.self, from: data)
            }
            if let room = read() { return room }
            // An older iOS may not read it without.
            part["coreModel"] = model
            return model == nil ? nil : read()
        }

        let rooms = storeys.compactMap(room)
        // Better one sheet with everything than two where something is missing.
        let isWhole = zip(storeys, rooms).allSatisfy { storey, room in
            room.walls.count == storey.walls.count && room.doors.count == storey.doors.count && room.windows.count == storey.windows.count
                && room.openings.count == storey.openings.count && room.objects.count == storey.objects.count
        }
        return rooms.count == storeys.count && isWhole ? rooms : nil
    }
}

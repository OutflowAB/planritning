import RoomPlan
import simd

// What the parts beside the scanning want to know, out of RoomPlan's own types. Everything they do with it is in files without
// RoomPlan, so that it can be tried on a Mac.

extension HomeFacts {
    /// `plan` is the same room as a `ScanPlan`, not turned: the floor surfaces are taken from the room, and have to lie under its
    /// walls.
    init(of room: CapturedRoom, as plan: ScanPlan) {
        let heights = room.walls.map { WallHeight(length: Double($0.dimensions.x), height: Double($0.dimensions.y)) }
        self.init(of: plan, floors: Self.floors(of: room), heights: heights)
        // Two storeys in one scan lie on each other when they are seen from above. That is not one floor's area.
        let levels = room.floors.map(\.transform.columns.3.y)
        if let low = levels.min(), let high = levels.max(), high - low > Self.anotherStorey { (area, height) = (nil, nil) }
    }

    /// Metres between two floor surfaces. A sunken living room is less, a storey is more.
    static let anotherStorey: Float = 1.5

    /// The floor surfaces seen from above, as `ScanPlan.init(capturedRoom:)` sees them.
    nonisolated static func floors(of room: CapturedRoom) -> [[PlanPoint]] {
        room.floors.map { floor in
            floor.polygonCorners.map { corner in
                let point = floor.transform * SIMD4(corner, 1)
                return PlanPoint(x: Double(point.x), y: Double(point.z))
            }
        }
    }
}

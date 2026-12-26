import Foundation
import RoomPlan

/// Rooms as RoomPlan gives them, made up. `CapturedRoom` can only be read and not built, so this writes its own format.
nonisolated struct RoomMaker {
    /// Seen from above, in metres. `x` to the right and `z` down on the paper, as `ScanPlan` has them.
    typealias Point = (x: Double, z: Double)

    private(set) var walls: [[String: Any]] = []
    private(set) var doors: [[String: Any]] = []
    private(set) var windows: [[String: Any]] = []
    private(set) var openings: [[String: Any]] = []
    private(set) var floors: [[String: Any]] = []
    private(set) var objects: [[String: Any]] = []
    private(set) var sections: [[String: Any]] = []

    /// Turned this many degrees round the start, as if the phone had been held another way when the scan began.
    var turned = 0.0
    private func place(_ point: Point) -> Point {
        let (c, s) = (cos(turned * .pi / 180), sin(turned * .pi / 180))
        return (point.x * c - point.z * s, point.x * s + point.z * c)
    }

    private func surface(_ kind: [String: Any], _ from: Point, _ to: Point, low: Double, height: Double, parent: String?) -> [String: Any] {
        let (a, b) = (place(from), place(to)), long = hypot(b.x - a.x, b.z - a.z), (dx, dz) = ((b.x - a.x) / long, (b.z - a.z) / long)
        return [
            "category": kind, "completedEdges": [], "confidence": ["high": [:]], "curve": NSNull(), "dimensions": [long, height, 0],
            "identifier": UUID().uuidString, "parentIdentifier": parent as Any? ?? NSNull(), "polygonCorners": [], "story": 0,
            "transform": [dx, 0, dz, 0, 0, 1, 0, 0, -dz, 0, dx, 0, (a.x + b.x) / 2, low + height / 2, (a.z + b.z) / 2, 1],
        ]
    }

    @discardableResult
    mutating func wall(_ from: Point, _ to: Point, floor: Double = 0, height: Double = 2.4) -> String {
        walls.append(surface(["wall": [:]], from, to, low: floor, height: height, parent: nil))
        return walls.last!["identifier"] as! String
    }
    mutating func door(_ from: Point, _ to: Point, in wall: String, floor: Double = 0) {
        doors.append(surface(["door": ["isOpen": false]], from, to, low: floor, height: 2, parent: wall))
    }
    mutating func window(_ from: Point, _ to: Point, in wall: String, low: Double = 0.9, height: Double = 1.2) {
        windows.append(surface(["window": [:]], from, to, low: low, height: height, parent: wall))
    }
    mutating func opening(_ from: Point, _ to: Point, in wall: String, floor: Double = 0) {
        openings.append(surface(["opening": [:]], from, to, low: floor, height: 2.1, parent: wall))
    }
    /// The corners go round the floor in either direction.
    mutating func floor(_ corners: [Point], at height: Double = 0) {
        let corners = corners.map(place)
        // Lying down: the surface's own y goes along the floor, and its z points up.
        floors.append([
            "category": ["floor": [:]], "completedEdges": [], "confidence": ["high": [:]], "curve": NSNull(), "dimensions": [1, 1, 0],
            "identifier": UUID().uuidString, "parentIdentifier": NSNull(), "polygonCorners": corners.map { [$0.x, -$0.z, 0] }, "story": 0,
            "transform": [1, 0, 0, 0, 0, 0, -1, 0, 0, 1, 0, 0, 0, height, 0, 1],
        ])
    }
    mutating func object(_ kind: String, at middle: Point, size: (width: Double, height: Double, depth: Double), floor: Double = 0) {
        let middle = place(middle), (c, s) = (cos(turned * .pi / 180), sin(turned * .pi / 180))
        objects.append([
            "attributes": [:], "category": [kind: [:]], "confidence": ["high": [:]], "dimensions": [size.width, size.height, size.depth],
            "identifier": UUID().uuidString, "parentIdentifier": NSNull(), "story": 0,
            "transform": [c, 0, s, 0, 0, 1, 0, 0, -s, 0, c, 0, middle.x, floor + size.height / 2, middle.z, 1],
        ])
    }
    mutating func name(_ label: String, at middle: Point, floor: Double = 0) {
        let middle = place(middle)
        sections.append(["center": [middle.x, floor, middle.z], "label": label, "story": 0])
    }

    /// Four walls and a floor, with a door in the wall nearest the top of the paper.
    mutating func room(_ label: String? = nil, _ x: Double, _ z: Double, _ width: Double, _ depth: Double, floor: Double = 0, height: Double = 2.4) {
        let top = wall((x, z), (x + width, z), floor: floor, height: height)
        wall((x + width, z), (x + width, z + depth), floor: floor, height: height)
        wall((x + width, z + depth), (x, z + depth), floor: floor, height: height)
        wall((x, z + depth), (x, z), floor: floor, height: height)
        door((x + 0.3, z), (x + 1.1, z), in: top, floor: floor)
        self.floor([(x, z), (x + width, z), (x + width, z + depth), (x, z + depth)], at: floor)
        if let label { name(label, at: (x + width / 2, z + depth / 2), floor: floor) }
    }

    func made() throws -> CapturedRoom {
        let raw: [String: Any] = [
            "coreModel": "", "doors": doors, "floors": floors, "objects": objects, "openings": openings, "sections": sections, "story": 0, "version": 2,
            "walls": walls, "windows": windows,
        ]
        return try JSONDecoder().decode(CapturedRoom.self, from: JSONSerialization.data(withJSONObject: raw))
    }
}

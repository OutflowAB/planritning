import ARKit
import RoomPlan
import SwiftUI

/// Makes the small paper's plan of what RoomPlan has found, about three times a second and off the main thread. One for each scan:
/// `begin` when the session runs, `saw` however often RoomPlan has something new, `end` when the scan is over.
@Observable
final class LivePlanFeed {
    /// Seconds between two looks. Slower on a phone that is hot, for the scan itself needs all there is.
    static let pause = 0.33, pauseWhenHot = 1.0

    /// Nil until RoomPlan has found a wall.
    private(set) var ink: LiveInk?
    /// Where the phone is and which way it looks. Apart from the plan, for it moves all the time and the walls do not.
    private(set) var walker: Walker?

    struct Walker: Equatable {
        var place: PlanPoint
        /// Radians. It goes on past a whole turn, so that the mark never spins back the long way.
        var way: Double
    }

    @ObservationIgnored private var newest: CapturedRoom?
    @ObservationIgnored private var work: Task<Void, Never>?

    func saw(_ room: CapturedRoom) { newest = room }

    func begin(_ session: ARSession) {
        guard ScanParts.growingPlan, work == nil else { return }
        work = Task { [weak self, weak session] in
            while !Task.isCancelled, let session, let self {
                let eye = look(from: session)
                if let ink, let eye, newest == nil, !ink.plan.frame.holds(eye.place) {
                    // Somebody has walked off the paper without anything new having been found.
                    self.ink = await Self.moved(ink, eye)
                } else if let room = newest {
                    newest = nil
                    let made = await Self.made(of: room, after: ink?.plan, eye)
                    if !Task.isCancelled, let made, made.plan != ink?.plan { ink = made }
                }
                let isHot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
                try? await Task.sleep(for: .seconds(isHot ? Self.pauseWhenHot : Self.pause))
            }
        }
    }

    /// The last plan stays, for the paper to lie there while RoomPlan works on the scan.
    func end() {
        work?.cancel()
        (work, newest, walker) = (nil, nil, nil)
    }

    private func look(from session: ARSession) -> (place: PlanPoint, height: Double)? {
        // Only the numbers are kept: ARKit has few pictures to give out, and stops when they are held on to.
        guard let camera = session.currentFrame?.camera, case .normal = camera.trackingState else { return nil }
        let place = camera.transform
        if let way = Self.way(of: place) {
            let before = walker?.way ?? way
            let next = Walker(
                place: PlanPoint(x: Double(place.columns.3.x), y: Double(place.columns.3.z)),
                way: before + (way - before).remainder(dividingBy: 2 * .pi)
            )
            if next != walker { walker = next }
        }
        return (PlanPoint(x: Double(place.columns.3.x), y: Double(place.columns.3.z)), Double(place.columns.3.y))
    }

    /// Which way one looks, seen from above, for a phone held upright. Pointed at the floor the camera looks nowhere, and it is the
    /// phone's upper end that says it.
    nonisolated static func way(of camera: simd_float4x4) -> Double? {
        let (ahead, top) = (-camera.columns.2, -camera.columns.0)
        let (x, y) = (Double(ahead.x - top.x * ahead.y), Double(ahead.z - top.z * ahead.y))
        return hypot(x, y) > 0.1 ? atan2(y, x) : nil
    }

    @concurrent nonisolated private static func made(
        of room: CapturedRoom, after before: LivePlan?, _ eye: (place: PlanPoint, height: Double)?
    ) async -> LiveInk? {
        let scan = LiveScan(room)
        return scan.walls.isEmpty && scan.floors.isEmpty ? nil : LiveInk(LivePlan(scan, after: before, eye: eye))
    }

    @concurrent nonisolated private static func moved(_ ink: LiveInk, _ eye: (place: PlanPoint, height: Double)) async -> LiveInk {
        LiveInk(ink.plan.reaching(eye.place))
    }
}

nonisolated extension LiveScan {
    init(_ room: CapturedRoom) {
        func above(_ point: SIMD4<Float>) -> PlanPoint { PlanPoint(x: Double(point.x), y: Double(point.z)) }
        func seen(_ surface: CapturedRoom.Surface) -> Surface {
            let half = Double(abs(surface.transform.columns.1.y) * surface.dimensions.y / 2), middle = Double(surface.transform.columns.3.y)
            return Surface(
                center: above(surface.transform.columns.3), direction: above(surface.transform.columns.0), width: Double(surface.dimensions.x),
                bottom: middle - half, top: middle + half,
                hasEnds: surface.completedEdges.isSuperset(of: [.left, .right]), hasEdges: !surface.completedEdges.isEmpty,
                isSure: surface.confidence != .low
            )
        }
        self.init(
            walls: room.walls.map(seen), doors: room.doors.map(seen), windows: room.windows.map(seen), openings: room.openings.map(seen),
            floors: room.floors.map { floor in
                Floor(outline: floor.polygonCorners.map { above(floor.transform * SIMD4($0, 1)) }, height: Double(floor.transform.columns.3.y))
            }
        )
    }
}

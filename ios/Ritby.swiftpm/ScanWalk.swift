import Observation
import RoomPlan
import SwiftUI

/// One walk with the camera: what has been found so far, and why it ended if nobody pressed "Klar". A new scan is a new one.
@Observable
final class ScanWalk {
    /// Nil for as long as nothing has gone wrong.
    private(set) var end: ScanEnd?
    /// The newest there is, many times a second, so no page watches it. If RoomPlan ends without a room, this is the scan. One that
    /// lacks most of what has been seen does not take its place.
    @ObservationIgnored private(set) var room: CapturedRoom?
    /// Metres of wall in the room that had the most of it.
    @ObservationIgnored private var most = 0.0
    /// So much of the walls has to be left. Where every inner wall was seen from both sides, and RoomPlan has made one wall of the two,
    /// about two thirds are, so less than this is a home that has been lost and not one that has been put right.
    nonisolated static let leastLeft = 0.6
    @ObservationIgnored let draft: DraftKeeper
    /// The small plan on the camera's picture.
    @ObservationIgnored let feed = LivePlanFeed()
    @ObservationIgnored private var isHeld = false

    init(end: ScanEnd? = nil, draft: DraftKeeper = DraftKeeper()) { (self.end, self.draft) = (end, draft) }

    /// For the camera's view, and nil for what is switched off: then it asks RoomPlan for nothing it did not ask for before.
    var whenSeen: ((CapturedRoom) -> Void)? { if ScanParts.watches { saw } else { nil } }
    var whenEnded: ((any Error) -> Void)? { if ScanParts.keepsWhatWasSeen { ended } else { nil } }

    func saw(_ room: CapturedRoom) {
        guard !isHeld else { return }
        feed.saw(room)
        guard !lacksMost(room) else { return }
        (self.room, most) = (room, max(most, Self.length(of: room)))
        if ScanParts.drafts { draft.saw { await Self.floors(of: room) } }
    }

    private static func length(of room: CapturedRoom) -> Double { room.walls.reduce(0) { $0 + Double($1.dimensions.x) } }
    private func lacksMost(_ room: CapturedRoom) -> Bool { Self.length(of: room) < most * Self.leastLeft }

    /// A walk up the stairs is a plan for each floor also in the draft.
    private static func floors(of room: CapturedRoom) async -> ScanDraft.Seen {
        let scan = await Task.detached { ScannedStoreys(room) }.value
        return scan.isSplit ? .init(plans: scan.plans, surfaces: scan.surfaces, began: scan.began)
            : .init(plans: [ScanPlan(capturedRoom: room)], surfaces: [HomeFacts.floors(of: room)])
    }

    /// About how large the home is so far. Nil until RoomPlan has found a floor.
    var area: Double? {
        let area = room.map { HomeFacts.joinedArea(of: HomeFacts.floors(of: $0)) } ?? 0
        return area > 0 ? area : nil
    }

    /// The first thing that went wrong is the reason. What follows from it is not.
    func ended(_ error: any Error) { end = end ?? ScanEnd(error) }

    /// The app has been left. ARKit goes on "from the last known state", and if the phone has moved in the meantime what it sees
    /// is put in the wrong place (sessionInterruptionEnded, ARSession.h). iOS may also close the app now, so what there is goes to
    /// the disk at once. `time` asks iOS to let the app finish that, and gives the time back.
    func hold(_ time: @escaping (Bool) -> Void = { _ in }) {
        guard !isHeld else { return }
        isHeld = ScanParts.endsWhenLeft
        guard ScanParts.drafts, let room else { return }
        time(true)
        Task {
            await draft.sawLast { await Self.floors(of: room) }
            time(false)
        }
    }

    /// Back again after that.
    var isCut: Bool { isHeld }
    func cut() { end = end ?? .leftTheApp }

    /// Something to show, should RoomPlan not give anything itself.
    var hasPlan: Bool { ScanParts.keepsWhatWasSeen && (room?.walls.count ?? 0) >= ScanDraft.leastWalls }

    /// What RoomPlan gave, or what it had found until then if that is all there is, or if most of it is gone from the answer: after a
    /// lost place or a visit to another app it may be a single wall. Nil if there is nothing to show, and then `end` says why.
    func best(of result: Result<CapturedRoom, any Error>) -> CapturedRoom? {
        if case .success(let answer) = result, !answer.walls.isEmpty {
            guard hasPlan, lacksMost(answer) else { return answer }
            end = end ?? .notAll
            return room
        }
        if case .failure(let error) = result { ended(error) }
        guard hasPlan else {
            end = end ?? .noWalls
            return nil
        }
        end = end ?? .somethingElse
        return room
    }

    /// The scan is safe on the disk, or somebody has said that it is to be thrown away.
    func finish() async { await draft.end() }
}

extension ScanEnd {
    init(_ error: any Error) {
        switch error as? RoomCaptureSession.CaptureError {
        case .exceedSceneSizeLimit: self = .tooLarge
        case .deviceTooHot: self = .tooHot
        case .worldTrackingFailure: self = .lostItsPlace
        default: self = .somethingElse
        }
    }
}

/// Around the camera. A banner at the top only makes the app inactive for a moment, and changes nothing. If one leaves the app, the
/// scan is closed on return with everything up to then.
struct EndsWhenLeft: ViewModifier {
    let walk: ScanWalk
    @Binding var stopRequested: Bool
    /// Asks iOS for time while the draft is written.
    let time: (Bool) -> Void
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.onChange(of: scenePhase) {
            if scenePhase == .background {
                walk.hold(time)
            } else if scenePhase == .active, walk.isCut, !stopRequested {
                walk.cut()
                stopRequested = true
            }
        }
    }
}

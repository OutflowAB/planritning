import Foundation

/// What RoomPlan has found so far, as much of it as one sees from above. Without RoomPlan in it, so that it can be tried on a Mac.
nonisolated struct LiveScan: Equatable, Sendable {
    /// A wall, door, window or opening.
    nonisolated struct Surface: Equatable, Sendable {
        var center: PlanPoint
        var direction: PlanPoint
        var width: Double
        /// Metres above where the phone was when the scan began.
        var bottom: Double
        var top: Double
        /// RoomPlan has seen both its ends.
        var hasEnds = false
        /// RoomPlan has seen at least one of its edges. It does not always say, see `LivePlan.tellsEdges`.
        var hasEdges = false
        var isSure = true
    }

    nonisolated struct Floor: Equatable, Sendable {
        var outline: [PlanPoint]
        var height: Double
    }

    var walls: [Surface] = []
    var doors: [Surface] = []
    var windows: [Surface] = []
    var openings: [Surface] = []
    var floors: [Floor] = []

    /// Metres between two floors that are not the same storey. A sunken living room is less.
    static let anotherStorey = 1.5

    /// Only the storey one stands on, when the scan has gone up or down the stairs. Two storeys on each other are not a plan.
    func storey(at eye: Double?) -> LiveScan {
        let heights = floors.map(\.height)
        guard let eye, let low = heights.min(), let high = heights.max(), high - low > Self.anotherStorey else { return self }
        // The phone is held at least this high above the floor.
        let ground = heights.filter { $0 < eye - 0.5 }.max() ?? low
        func isHere(_ surface: Surface) -> Bool { (ground - 0.3...ground + 2.6).contains((surface.bottom + surface.top) / 2) }
        return LiveScan(
            walls: walls.filter(isHere), doors: doors.filter(isHere), windows: windows.filter(isHere), openings: openings.filter(isHere),
            floors: floors.filter { abs($0.height - ground) < Self.anotherStorey }
        )
    }
}

/// The home from above while somebody walks through it: what is seen, and what is missing. Made anew a few times a second from the
/// one before, so that the paper lies still.
nonisolated struct LivePlan: Equatable, Sendable {
    /// Turns the small paper off, and gives back RoomPlan's own model in its place.
    static let isOn = true

    nonisolated struct Line: Equatable, Sendable {
        var from: PlanPoint
        var to: PlanPoint
        var length: Double { (to - from).length }
    }

    /// Where the paper is held over the home.
    nonisolated struct Frame: Equatable, Sendable {
        /// Radians that the home is turned for its walls to run along the paper.
        var turn = 0.0
        /// On the paper, in metres, after it has been turned.
        var middle = PlanPoint(x: 0, y: 0)
        var size = PlanPoint(x: LivePlan.leastSize, y: LivePlan.leastSize)

        func turned(_ point: PlanPoint) -> PlanPoint {
            let (c, s) = (cos(turn), sin(turn))
            return PlanPoint(x: point.x * c - point.y * s, y: point.x * s + point.y * c)
        }

        func holds(_ point: PlanPoint) -> Bool {
            let place = turned(point) - middle
            return abs(place.x) <= size.x / 2 && abs(place.y) <= size.y / 2
        }
    }

    /// Walls that RoomPlan has seen from one end to the other, and those it has only begun to see.
    var walls: [Line] = []
    var begun: [Line] = []
    var doors: [HomeModel.Door] = []
    var windows: [Line] = []
    var openings: [Line] = []
    var floors: [[PlanPoint]] = []
    /// Where the floor ends and there is no wall.
    var missing: [Line] = []
    var frame = Frame()

    /// RoomPlan has said of at least one wall which edges it has seen. In a finished scan it says it of none, though all of them
    /// are there, so before it has said anything a wall is judged by how sure RoomPlan is.
    private(set) var tellsEdges = false
    /// How many times in a row the walls have run another way than the paper.
    private var askew = 0

    // MARK: Limits

    /// Metres. The least that the paper shows, for the first wall not to fill it.
    static let leastSize = 5.0
    /// How much more of the home's size the paper gets where the home has grown out of it, so that it need not be moved for the next
    /// wall as well, and how much there is round the home when it is laid anew.
    static let ahead = 0.25
    static let margin = 0.1
    /// The paper is moved nearer only when the home is so small on it.
    static let tooSmall = 0.45
    /// Degrees that the walls may lie askew on the paper, and for how many looks in a row.
    static let level = 1.5
    static let looks = 3

    init() {}

    /// `eye` is where the phone is, and how high.
    init(_ scan: LiveScan, after before: LivePlan?, eye: (place: PlanPoint, height: Double)? = nil) {
        let scan = scan.storey(at: eye?.height)
        tellsEdges = before?.tellsEdges == true || scan.walls.contains(where: \.hasEdges)

        let standing = scan.walls.filter { $0.width > 0.01 && $0.direction.length > 0 }
        func measured(_ surfaces: [LiveScan.Surface], _ kind: MeasuredOpening.Kind) -> [MeasuredOpening] {
            surfaces.map { MeasuredOpening(kind: kind, center: $0.center, width: $0.width, direction: $0.direction) }
        }
        // The doors and windows are put in their walls in the same way as in the finished plan.
        let plan = ScanPlan(
            walls: standing.map { MeasuredWall(center: $0.center, direction: $0.direction, length: $0.width, thickness: nil) },
            openings: measured(scan.doors, .door) + measured(scan.windows, .window) + measured(scan.openings, .opening), rooms: [], objects: []
        )
        for (index, wall) in plan.walls.enumerated() {
            // Those that come after are pieces round a door or a window without a wall.
            let isSeen = index >= standing.count || (standing[index].isSure && (standing[index].hasEnds || !tellsEdges))
            if isSeen { walls.append(Line(from: wall.start, to: wall.end)) } else { begun.append(Line(from: wall.start, to: wall.end)) }
        }
        func line(_ opening: ScanPlan.Opening) -> Line {
            let wall = plan.walls[opening.wall], along = (wall.end - wall.start).unit
            return Line(from: wall.start + along * opening.offset, to: wall.start + along * (opening.offset + opening.width))
        }
        windows = plan.windows.map(line)
        openings = plan.openings.map(line)
        doors = plan.doors.map(line).map { door in
            HomeModel.Door(hinge: door.from, closed: door.to, open: door.from + (door.to - door.from).aside * -1)
        }
        floors = scan.floors.map(\.outline).filter { $0.count > 2 }
        missing = FloorEdges.gaps(in: floors, walls: plan.walls).map { Line(from: $0.start, to: $0.end) }
        lay(before, over: plan.walls, eye?.place)
    }

    /// The paper lies as it lay, unless something is outside it or the walls have run another way for a while.
    private mutating func lay(_ before: LivePlan?, over walls: [ScanPlan.Wall], _ eye: PlanPoint?) {
        frame = before?.frame ?? Frame()
        let places = (self.walls + begun).flatMap { [$0.from, $0.to] } + doors.map(\.open) + floors.joined() + [eye].compactMap(\.self)
        let isOutside = !places.allSatisfy(frame.holds)
        var isTurned = false
        if let turn = Self.turn(of: walls, near: frame.turn) {
            let isFirst = before.map { $0.walls.isEmpty && $0.begun.isEmpty } ?? true
            askew = abs(turn - frame.turn) > Self.level * .pi / 180 ? (before?.askew ?? 0) + 1 : 0
            // When it has to be moved, both are done at once.
            if isFirst || askew >= (isOutside ? 1 : Self.looks) { (frame.turn, askew, isTurned) = (turn, 0, true) }
        }
        let points = places.map(frame.turned)
        guard let first = points.first else { return }
        let low = points.reduce(first) { PlanPoint(x: min($0.x, $1.x), y: min($0.y, $1.y)) }
        let high = points.reduce(first) { PlanPoint(x: max($0.x, $1.x), y: max($0.y, $1.y)) }
        let size = high - low
        let isTooSmall = max(size.x / frame.size.x, size.y / frame.size.y) < Self.tooSmall && max(frame.size.x, frame.size.y) > Self.leastSize
        if isTurned || isTooSmall {
            frame.middle = (low + high) * 0.5
            let more = max(size.x, size.y) * Self.margin * 2
            frame.size = PlanPoint(x: max(size.x + more, Self.leastSize), y: max(size.y + more, Self.leastSize))
        } else if isOutside {
            // It gets room to grow where it is growing, and lies close to the edge where it is not.
            let more = max(size.x, size.y, Self.leastSize) * Self.ahead
            func grown(_ from: Double, _ to: Double, _ low: Double, _ high: Double) -> (Double, Double) {
                (low < from ? low - more : max(from, low - more), high > to ? high + more : min(to, high + more))
            }
            let (from, to) = (frame.middle - frame.size * 0.5, frame.middle + frame.size * 0.5)
            let (x, y) = (grown(from.x, to.x, low.x, high.x), grown(from.y, to.y, low.y, high.y))
            frame.middle = PlanPoint(x: (x.0 + x.1) / 2, y: (y.0 + y.1) / 2)
            frame.size = PlanPoint(x: x.1 - x.0, y: y.1 - y.0)
        }
    }

    /// The same plan on a paper that also holds a place outside it.
    func reaching(_ place: PlanPoint) -> LivePlan {
        var plan = self
        plan.lay(self, over: [], place)
        return plan
    }

    /// The turn that makes these walls run along the paper. A quarter turn more would do as well, so it is the one nearest to how the
    /// paper lies: it never goes round when the walls settle.
    private static func turn(of walls: [ScanPlan.Wall], near lies: Double) -> Double? {
        var (c, s) = (0.0, 0.0)
        for wall in walls {
            let run = wall.end - wall.start
            let angle = atan2(run.y, run.x)
            c += run.length * cos(4 * angle)
            s += run.length * sin(4 * angle)
        }
        guard hypot(c, s) > 0.5 else { return nil }
        let turn = -atan2(s, c) / 4
        return turn + ((lies - turn) / (.pi / 2)).rounded() * (.pi / 2)
    }

    /// Under the large paper.
    var words: String? {
        if !missing.isEmpty { return "Där det är streckat syns ingen vägg. Är det glas säger du det efteråt." }
        if !begun.isEmpty { return "Tunna väggar är inte sedda hela vägen." }
        return nil
    }
}

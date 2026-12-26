import Foundation

// A scan that went up or down the stairs, taken apart into one plan for each floor. Plain geometry with no RoomPlan in it, so
// that it can be checked on a Mac. What it does to a CapturedRoom stands in ScannedStoreys.swift.
//
// A floor is a height that walls, doors and furniture stand on. Two heights belong on different sheets when one lies on top of
// the other. A step down to a living room, or the two halves of a split-level house, lie beside each other and stay on one.

/// What RoomPlan measured with the heights kept. Metres; heights are from where the phone was when the scan began.
nonisolated struct ScannedHome: Equatable {
    /// A wall, or a door, window or opening in one.
    nonisolated struct Upright: Equatable {
        var from: PlanPoint
        var to: PlanPoint
        var bottom: Double
        var top: Double
        /// The wall it sits in, when RoomPlan has said so.
        var wall: Int?
        /// RoomPlan's own number for the floor. Developers report that it is always 0, so it only supports what the heights say.
        var story = 0

        var length: Double { (to - from).length }
        var middle: PlanPoint { (from + to) * 0.5 }
        var height: Double { top - bottom }
    }

    nonisolated struct Thing: Equatable {
        var category: String
        /// Its four corners seen from above.
        var corners: [PlanPoint]
        var bottom: Double
        var top: Double

        var center: PlanPoint { corners.reduce(PlanPoint(x: 0, y: 0), +) * (1 / Double(max(corners.count, 1))) }
    }

    nonisolated struct Ground: Equatable {
        var outline: [PlanPoint]
        var height: Double
    }

    nonisolated struct Name: Equatable {
        /// RoomPlan's own word: kitchen, bathroom, unidentified…
        var label: String
        var center: PlanPoint
        /// In Apple's own scans this is the same for every room and says nothing.
        var height: Double
        var story = 0
    }

    var walls: [Upright]
    var doors: [Upright] = []
    var windows: [Upright] = []
    var openings: [Upright] = []
    var objects: [Thing] = []
    var floors: [Ground] = []
    var names: [Name] = []
}

/// One sheet. The numbers are places in the lists of the `ScannedHome` it was made from. A wall or a staircase may be on two.
nonisolated struct Storey: Equatable {
    /// The heights of its floor, the lowest first. More than one where it goes in steps.
    var heights: [Double]
    var walls: [Int] = []
    var doors: [Int] = []
    var windows: [Int] = []
    var openings: [Int] = []
    var objects: [Int] = []
    /// The largest first.
    var floors: [Int] = []
    var names: [Int] = []
}

nonisolated struct StoreySplit: Equatable {
    /// How to cut. `best` is what the measurements say, `whole` leaves everything on one sheet, and `other` is the second most
    /// likely. For a button beside the sheets, when `hasOther`.
    nonisolated enum Cut { case best, whole, other }

    /// Something a person should look at before the plan is saved.
    nonisolated enum Doubt: CaseIterable {
        case anotherFloor, halfLevels, throughFloors, walls, names
    }

    /// The lowest first. Never empty. One means that nothing was cut.
    var storeys: [Storey]
    /// The storey the phone stood on when the scan began.
    var began = 0
    var doubts: [Doubt] = []
    /// There is another way to cut that is not unlikely.
    var hasOther = false

    var isSplit: Bool { storeys.count > 1 }
}

nonisolated enum Storeys {
    /// Metres and square metres. Where nothing else is said they are chosen from the homes this was tried on (Apple's eleven
    /// rooms, a real house with four floors from Polycam and made-up ones), and none has been tried on a scan up a staircase.
    nonisolated enum Limits {
        /// Heights within this are the same floor. RoomPlan gives every wall in one scan the same lower edge; Apple's rooms,
        /// scanned one by one in the same home, differ by 0.09.
        static let sameHeight = 0.2
        /// What stands on a floor may be this far from its height. One or two steps in a home are less.
        static let standsOn = 0.35
        /// From one floor to the one above. The lowest ceiling in a cellar is about 1.9, and a floor is at least 0.2 thick. The
        /// lowest in the real house is 2.46.
        static let wholeStorey = 2.1
        /// Less than this is steps in the same floor, and never a floor to ask about. Half a storey is 1.2 to 1.5.
        static let steps = 1.0, halfway = 1.6
        /// A wall lower than this is a railing or a piece above something.
        static let realWall = 1.2
        /// A floor of its own has this much wall and this much area. A bathroom of 4 m² has 8 m of wall.
        static let leastWall = 5.0, leastArea = 4.0
        /// Two heights share a sheet if no more than this lies on top of the other: square metres, and part of the smaller one.
        static let mayOverlap = 2.0, mayOverlapPart = 0.2
        /// A plan is a cut through the home about here above its floor.
        static let cut = 1.2
        /// A wall from the floor below is also on this one if it reaches this far above it.
        static let reaches = 1.6
        /// The walls round a staircase, about. More wall than this through two floors is worth a word.
        static let stairwell = 8.0
        /// Loose walls that together are longer than this are worth a word.
        static let loose = 3.0
        /// The phone is held at least this far above the floor.
        static let heldAbove = 0.3
        /// A room's name is looked for among things this far away.
        static let nameReach = 3.0
    }

    static func split(_ home: ScannedHome, _ cut: StoreySplit.Cut = .best) -> StoreySplit {
        let all = whole(home)
        guard cut != .whole, home.isMeasured else { return all }
        let levels = Levels(home)
        let best = levels.sheets(.best), other = levels.sheets(.other)
        let hasOther = other != best
        let asks = levels.hasPerhaps ? [StoreySplit.Doubt.anotherFloor] : []
        let sheets = cut == .other ? other : best
        guard sheets.count > 1 else {
            var one = all
            (one.doubts, one.hasOther, one.storeys[0].heights) = (asks, hasOther, [levels.mainHeight])
            if asks.isEmpty { one.storeys[0] = own(one.storeys[0], in: home) }
            return one
        }
        var split = Sorting(home, levels, sheets).split()
        if cut == .best { split.doubts.insert(contentsOf: asks, at: 0) }
        split.hasOther = hasOther
        return split
    }

    /// Without the wall that was seen up or down the stairs and is of no floor that was scanned. On the sheet it would run straight
    /// across the hall. A wall in a stairwell that also goes through this floor stays, and so does everything in most homes.
    private static func own(_ storey: Storey, in home: ScannedHome) -> Storey {
        let floor = storey.heights[0]
        func isHere(_ one: ScannedHome.Upright) -> Bool {
            abs(one.bottom - floor) < Limits.wholeStorey || (one.bottom <= floor + Limits.cut && floor + Limits.cut <= one.top)
        }
        var own = storey
        own.walls.removeAll { !isHere(home.walls[$0]) }
        guard !own.walls.isEmpty, own.walls.count < storey.walls.count else { return storey }
        own.doors.removeAll { !isHere(home.doors[$0]) }
        own.windows.removeAll { index in home.windows[index].wall.map { !own.walls.contains($0) } ?? !isHere(home.windows[index]) }
        own.openings.removeAll { !isHere(home.openings[$0]) }
        own.objects.removeAll { abs(home.objects[$0].bottom - floor) >= Limits.wholeStorey }
        own.floors.removeAll { abs(home.floors[$0].height - floor) >= Limits.wholeStorey }
        return own
    }

    /// Everything on one sheet, as it was scanned.
    private static func whole(_ home: ScannedHome) -> StoreySplit {
        let low = home.walls.map(\.bottom).min() ?? 0
        return StoreySplit(storeys: [Storey(
            heights: [low], walls: Array(home.walls.indices), doors: Array(home.doors.indices), windows: Array(home.windows.indices),
            openings: Array(home.openings.indices), objects: Array(home.objects.indices), floors: Array(home.floors.indices),
            names: Array(home.names.indices)
        )])
    }
}

// MARK: - Which heights there are

private nonisolated struct Levels {
    typealias Limits = Storeys.Limits
    /// Whether a height is a floor of its own.
    enum Strength { case no, perhaps, surely }

    struct Level {
        var height: Double
        /// The walls that stand on it.
        var walls: [Int] = []
        var strength = Strength.no
        /// What it lies over, by its own walls if they are enough, and with those that only pass through it.
        var cover: FloorCover
        var whole: FloorCover
    }

    let home: ScannedHome
    private(set) var all: [Level] = []

    /// These always stand on the floor. Cupboards, sinks, ovens and televisions may hang on a wall.
    static let standing: Set = ["bed", "toilet", "bathtub", "sofa", "table", "chair", "washerDryer", "stove", "refrigerator", "fireplace"]

    init(_ home: ScannedHome) {
        self.home = home
        let place = FloorCover.Place(around: home.walls.flatMap { [$0.from, $0.to] })
        let nothing = FloorCover(place, walls: [ScannedHome.Upright](), floors: [])
        all = Self.heights(of: home).map { Level(height: $0, cover: nothing, whole: nothing) }
        for (index, wall) in home.walls.enumerated() {
            guard let level = nearest(to: wall.bottom), abs(all[level].height - wall.bottom) <= Limits.standsOn else { continue }
            all[level].walls.append(index)
        }
        for index in all.indices { weigh(index, place) }
        if let base { all[base].strength = .surely }
    }

    /// Where the most wall stands. That is always a floor.
    private var base: Int? { all.indices.max { length(all[$0].walls) < length(all[$1].walls) } }

    var mainHeight: Double { base.map { all[$0].height } ?? 0 }

    private func length(_ walls: [Int]) -> Double {
        walls.map { home.walls[$0] }.filter { $0.height >= Limits.realWall }.reduce(0) { $0 + $1.length }
    }

    private func nearest(to height: Double) -> Int? { all.indices.min { abs(all[$0].height - height) < abs(all[$1].height - height) } }

    /// The heights that things stand on, the strongest first and then what is left when they are taken away. That way a wall in a
    /// stairwell that begins halfway up cannot make two floors run together.
    private static func heights(of home: ScannedHome) -> [Double] {
        var signs = home.walls.map { ($0.bottom, $0.height >= Limits.realWall ? $0.length : $0.length / 2) }
        signs += (home.doors + home.openings).map { ($0.bottom, 1) }
        signs += home.objects.filter { standing.contains($0.category) }.map { ($0.bottom, 0.5) }
        signs += home.floors.map { ($0.height, 2) }
        var heights: [Double] = []
        while !signs.isEmpty {
            func near(_ height: Double) -> [(Double, Double)] { signs.filter { abs($0.0 - height) <= Limits.sameHeight } }
            let strongest = signs.map { near($0.0) }.max { $0.reduce(0) { $0 + $1.1 } < $1.reduce(0) { $0 + $1.1 } }!
            let weight = strongest.reduce(0) { $0 + $1.1 }
            guard weight >= 1 else { break }
            let height = strongest.reduce(0) { $0 + $1.0 * $1.1 } / weight
            heights.append(height)
            signs.removeAll { abs($0.0 - height) <= max(Limits.standsOn, Limits.sameHeight) }
        }
        return heights.sorted()
    }

    private mutating func weigh(_ index: Int, _ place: FloorCover.Place) {
        let height = all[index].height
        func stands(_ bottom: Double) -> Bool { abs(bottom - height) <= Limits.standsOn }
        // In an attic the low walls under the roof shut in as well as any.
        let own = all[index].walls.map { home.walls[$0] }
        // Outer walls are the same plane on both floors, so RoomPlan may give one wall for both.
        let through = home.walls.filter { $0.bottom < height - Limits.standsOn && $0.top >= height + Limits.reaches }
        let floors = home.floors.filter { stands($0.height) }.map(\.outline)

        let alone = FloorCover(place, walls: own, floors: [])
        let together = FloorCover(place, walls: own + through, floors: floors)
        // The others may shut in the half beside it as well.
        all[index].cover = alone.area >= Limits.leastArea ? alone : together
        all[index].whole = together

        let doors = (home.doors + home.openings).count { stands($0.bottom) }
        let things = home.objects.count { Self.standing.contains($0.category) && stands($0.bottom) }
        let floor = floors.reduce(0) { $0 + polygonArea($1) }
        let wall = length(all[index].walls)
        // RoomPlan's own number, when it says that this is another floor than the rest.
        let numbers = Set(all[index].walls.map { home.walls[$0].story }), others = Set(home.walls.map(\.story))
        let isNumbered = numbers.count == 1 && others.count > 1

        let isWalled = wall >= Limits.leastWall && together.area >= Limits.leastArea
        let isUsed = doors > 0 || things > 1 || floor >= Limits.leastArea || isNumbered
        // Doors alone are not enough: there are doors to cupboards above wardrobes.
        let isMerged = doors > 1 && together.area >= Limits.leastArea && (wall >= Limits.leastWall / 2 || things > 0 || floor >= Limits.leastArea)
        // Walls and nothing else may be what is left above wide openings in a room with a high ceiling.
        let isBare = alone.area >= Limits.leastArea, isOutside = isOutside(own)
        if isWalled && (isUsed || isBare && isOutside) || isMerged {
            all[index].strength = .surely
        } else if doors > 0 || things > 1 || floor >= Limits.leastArea || (wall >= Limits.leastWall && (isOutside || isBare)) {
            all[index].strength = .perhaps
        }
    }

    /// Whether these walls go on above the ceiling or below the floor of the rest. The piece of wall that is seen above a wide
    /// opening does not, however high the room is.
    private func isOutside(_ walls: [ScannedHome.Upright]) -> Bool {
        guard let base else { return false }
        let rest = all[base].walls.map { home.walls[$0] }
        let low = rest.map(\.bottom).min() ?? 0, high = rest.map(\.top).max() ?? 0
        return walls.contains { $0.bottom < low - Limits.steps || $0.top > high + Limits.steps }
    }

    // MARK: Which of them share a sheet

    private func overlap(_ one: Int, _ other: Int) -> Bool {
        // Nobody walks under a floor this low. The rooms round a sunken one shut it in as well, and that is not to lie over it.
        guard abs(all[one].height - all[other].height) >= Limits.steps else { return false }
        let shared = all[one].cover.shared(with: all[other].cover), smaller = min(all[one].cover.area, all[other].cover.area)
        return shared > max(Limits.mayOverlap, Limits.mayOverlapPart * smaller) || shared > smaller / 2
    }

    /// Something that may be a floor and is not drawn as one.
    var hasPerhaps: Bool { !left(by: grouped(isUp: true) { all[$0].strength == .surely }).isEmpty }

    private func left(by sheets: [[Int]]) -> [Int] {
        let drawn = Set(sheets.joined())
        return all.indices.filter { level in
            all[level].strength == .perhaps && !drawn.contains(level)
                && drawn.allSatisfy { abs(all[$0].height - all[level].height) >= Limits.halfway || overlap($0, level) }
                && drawn.contains { abs(all[$0].height - all[level].height) >= Limits.halfway }
        }
    }

    /// The levels of every sheet, the lowest first.
    func sheets(_ cut: StoreySplit.Cut) -> [[Int]] {
        let best = grouped(isUp: true) { all[$0].strength == .surely }
        guard cut == .other else { return best }
        // The loft or the cellar stairs that were too little to be sure of.
        if !left(by: best).isEmpty { return grouped(isUp: true) { all[$0].strength != .no } }
        // In a split-level house a half can go with the one above it or the one below.
        return grouped(isUp: false) { all[$0].strength == .surely }
    }

    private func grouped(isUp: Bool, _ isFloor: (Int) -> Bool) -> [[Int]] {
        var sheets: [[Int]] = []
        let floors = all.indices.filter(isFloor)
        for level in isUp ? floors : floors.reversed() {
            if let last = sheets.last, abs(all[last[0]].height - all[level].height) < Limits.wholeStorey, !last.contains(where: { overlap($0, level) }) {
                sheets[sheets.count - 1].append(level)
            } else {
                sheets.append([level])
            }
        }
        if !isUp { sheets.reverse() }
        // Steps down to a room that is too small to be a floor of its own.
        for level in all.indices where !isFloor(level) {
            func apart(_ sheet: Int) -> Double { sheets[sheet].map { abs(all[$0].height - all[level].height) }.min()! }
            // The landing in a staircase is not a room.
            guard let sheet = sheets.indices.min(by: { apart($0) < apart($1) }), !sheets[sheet].contains(where: { overlap($0, level) }),
                  apart(sheet) < Limits.steps || (apart(sheet) < Limits.halfway && all[level].cover.area >= Limits.leastArea)
            else { continue }
            sheets[sheet].append(level)
        }
        return sheets.map { $0.sorted() }
    }
}

// MARK: - What goes on which sheet

private nonisolated struct Sorting {
    typealias Limits = Storeys.Limits
    let home: ScannedHome
    let levels: Levels
    let sheets: [[Int]]

    init(_ home: ScannedHome, _ levels: Levels, _ sheets: [[Int]]) { (self.home, self.levels, self.sheets) = (home, levels, sheets) }

    /// How high the floor of a sheet lies here. Only a sheet with steps in it has more than one answer.
    private func floor(_ sheet: Int, at point: PlanPoint) -> Double {
        let own = sheets[sheet]
        guard own.count > 1 else { return levels.all[own[0]].height }
        let over = own.filter { levels.all[$0].cover.covers(point) }
        let near = (over.isEmpty ? own : over).min { distance($0, point) < distance($1, point) }!
        return levels.all[over.count == 1 ? over[0] : near].height
    }

    private func distance(_ level: Int, _ point: PlanPoint) -> Double {
        levels.all[level].walls.map { Self.distance(from: point, home.walls[$0].from, home.walls[$0].to) }.min() ?? .infinity
    }

    private static func distance(from point: PlanPoint, _ from: PlanPoint, _ to: PlanPoint) -> Double {
        let run = to - from, length = run.dot(run)
        let along = length > 0 ? min(max((point - from).dot(run) / length, 0), 1) : 0
        return (point - (from + run * along)).length
    }

    /// The highest sheet whose floor lies under this height here, or the lowest.
    private func under(_ height: Double, at point: PlanPoint) -> Int {
        sheets.indices.last { floor($0, at: point) <= height } ?? 0
    }

    func split() -> StoreySplit {
        var storeys = sheets.map { sheet in Storey(heights: sheet.map { levels.all[$0].height }) }
        var doubts: Set<StoreySplit.Doubt> = []

        // Walls.
        var loose = 0.0, through = 0.0
        let stairs = home.objects.filter { $0.category == "stairs" }
        let walls = home.walls.indices.map { index in
            let wall = home.walls[index]
            let (on, isLoose) = sheetsOfWall(index)
            if isLoose { loose += wall.length }
            if on.count > 1, !stairs.contains(where: { stair in
                stair.corners.contains { Self.distance(from: $0, wall.from, wall.to) < 1 }
            }) { through += wall.length }
            return on
        }
        for (index, on) in walls.enumerated() { for sheet in on { storeys[sheet].walls.append(index) } }
        if loose > Limits.loose { doubts.insert(.walls) }
        if through > Limits.stairwell { doubts.insert(.throughFloors) }
        if !agreesWithRoomPlan(walls) { doubts.insert(.walls) }

        // What is in them. A door stands on its floor, wherever its wall goes. A window follows its wall and not its own height,
        // so a high one in the entrance hall stays there.
        for (index, door) in home.doors.enumerated() { storeys[sheet(ofDoor: door, walls)].doors.append(index) }
        for (index, opening) in home.openings.enumerated() { storeys[sheet(ofDoor: opening, walls)].openings.append(index) }
        for (index, window) in home.windows.enumerated() { for sheet in sheetsOfWindow(window, walls) { storeys[sheet].windows.append(index) } }

        for (index, thing) in home.objects.enumerated() { for sheet in sheetsOfThing(thing) { storeys[sheet].objects.append(index) } }

        // The floors themselves.
        for (index, ground) in home.floors.enumerated() {
            let sheet = sheets.indices.min { apart($0, ground.height) < apart($1, ground.height) }!
            storeys[sheet].floors.append(index)
        }
        for sheet in storeys.indices {
            storeys[sheet].floors.sort { polygonArea(home.floors[$0].outline) > polygonArea(home.floors[$1].outline) }
            // One surface for the whole house may be the shape of all its floors together, and the web puts walls along its edge.
            let walls = storeys[sheet].walls
            if home.floors.count < sheets.count { storeys[sheet].floors.removeAll { !fits(home.floors[$0].outline, walls) } }
        }

        for (index, name) in home.names.enumerated() {
            if let sheet = sheet(ofName: name) {
                storeys[sheet].names.append(index)
            } else if name.label != "unidentified" {
                doubts.insert(.names)
            }
        }

        if storeys.contains(where: { $0.heights.last! - $0.heights[0] >= Limits.steps }) { doubts.insert(.halfLevels) }
        let began = under(-Limits.heldAbove, at: PlanPoint(x: 0, y: 0))
        return StoreySplit(storeys: storeys, began: began, doubts: StoreySplit.Doubt.allCases.filter(doubts.contains))
    }

    private func apart(_ sheet: Int, _ height: Double) -> Double { sheets[sheet].map { abs(levels.all[$0].height - height) }.min()! }

    private func sheetsOfWall(_ index: Int) -> (on: [Int], isLoose: Bool) {
        let wall = home.walls[index]
        let floors = sheets.indices.map { floor($0, at: wall.middle) }
        if let own = sheets.indices.first(where: { sheets[$0].contains { levels.all[$0].walls.contains(index) } }) {
            let above = sheets.indices.filter { $0 > own && wall.bottom < floors[$0] && wall.top >= floors[$0] + Limits.reaches }
            return ([own] + above, false)
        }
        // It stands on no floor: a stairwell that begins halfway up, or a wall that was only seen above something. It is on the
        // floors where a cut at the usual height goes through it.
        let through = sheets.indices.filter { wall.bottom <= floors[$0] + Limits.halfway && wall.top >= floors[$0] + Limits.cut }
        if !through.isEmpty { return (through, false) }
        return ([under((wall.bottom + wall.top) / 2, at: wall.middle)], true)
    }

    private func sheet(ofDoor door: ScannedHome.Upright, _ walls: [[Int]]) -> Int {
        let near = sheets.indices.min { abs(floor($0, at: door.middle) - door.bottom) < abs(floor($1, at: door.middle) - door.bottom) }!
        if abs(floor(near, at: door.middle) - door.bottom) <= Limits.standsOn { return near }
        return sheetsOfWindow(door, walls)[0]
    }

    private func sheetsOfWindow(_ window: ScannedHome.Upright, _ walls: [[Int]]) -> [Int] {
        let middle = window.middle, height = (window.bottom + window.top) / 2
        let wall = window.wall ?? home.walls.indices.filter {
            Self.distance(from: middle, home.walls[$0].from, home.walls[$0].to) <= ScanPlan.openingTolerance
                && home.walls[$0].bottom - Limits.standsOn <= height && height <= home.walls[$0].top + Limits.standsOn
        }.min { abs(home.walls[$0].bottom - window.bottom) < abs(home.walls[$1].bottom - window.bottom) }
        guard let wall, walls.indices.contains(wall) else { return [under(height, at: middle)] }
        guard walls[wall].count > 1 else { return walls[wall] }
        // A window as high as two floors is on both.
        let cut = walls[wall].filter {
            let cut = floor($0, at: middle) + Limits.cut
            return window.bottom <= cut && cut <= window.top
        }
        return cut.isEmpty ? [walls[wall].last { floor($0, at: middle) <= height } ?? walls[wall][0]] : cut
    }

    private func sheetsOfThing(_ thing: ScannedHome.Thing) -> [Int] {
        let center = thing.center
        let stands = under(thing.bottom + Limits.standsOn, at: center)
        guard thing.category == "stairs", stands + 1 < sheets.count else { return [stands] }
        // Stairs are on the floor they go from and the one they come to. A few steps, or half a flight in a house with halves,
        // stay where they are.
        let above = floor(stands + 1, at: center)
        let reaches = thing.top >= above - Limits.steps
        let endsHere = sheets[stands].contains { abs(levels.all[$0].height - thing.top) <= Limits.standsOn && levels.all[$0].height > thing.bottom + Limits.standsOn }
        return reaches || (thing.top - thing.bottom >= Limits.realWall && !endsHere) ? [stands, stands + 1] : [stands]
    }

    /// Whether a floor surface has the shape of these walls and no more.
    private func fits(_ outline: [PlanPoint], _ walls: [Int]) -> Bool {
        let points = walls.flatMap { [home.walls[$0].from, home.walls[$0].to] }
        guard let low = points.lowest, let high = points.highest, let from = outline.lowest, let to = outline.highest else { return false }
        let slack = 0.5
        return from.x > low.x - slack && from.y > low.y - slack && to.x < high.x + slack && to.y < high.y + slack
    }

    // MARK: Names of rooms

    /// The things one finds in a room with this name and seldom in the others. A sink is in two of them, a table in all.
    private static let belongs: [String: Set<String>] = [
        "kitchen": ["stove", "oven", "refrigerator", "dishwasher"], "bathroom": ["toilet", "bathtub"], "bedroom": ["bed"],
        "livingRoom": ["sofa", "fireplace"], "diningRoom": ["chair"],
    ]

    /// Nil when nothing tells where the name belongs. A room without a name is seen at once, and a kitchen on the wrong floor is not.
    private func sheet(ofName name: ScannedHome.Name) -> Int? {
        let heights = home.names.map(\.height)
        if heights.max()! - heights.min()! >= Limits.halfway {
            return sheets.indices.last { floor($0, at: name.center) <= name.height + Limits.standsOn } ?? 0
        }
        if let told = sheetByNumber(name) { return told }
        let fits = sheets.indices.map { room(under: name, on: $0) }
        let likely = sheets.indices.filter { fits[$0] > 0 }
        if likely.count == 1 { return likely[0] }
        // Only one floor has a room here.
        let over = sheets.indices.filter { sheet in sheets[sheet].contains { levels.all[$0].whole.covers(name.center) } }
        if likely.isEmpty { return over.count == 1 && fits[over[0]] == 0 ? over[0] : nil }
        // Two bathrooms on top of each other, with a name for each. Then it is no matter which of the names goes where.
        let alike = home.names.filter { other in
            other.label == name.label && (other.center - name.center).length < Limits.nameReach && sheets.indices.filter { room(under: other, on: $0) > 0 } == likely
        }
        guard alike.count == likely.count, let place = alike.firstIndex(of: name) else { return nil }
        return likely[place]
    }

    /// How well the things in the room round this name go with it on a sheet: one for each that belongs, one less for each that
    /// belongs in another room.
    private func room(under name: ScannedHome.Name, on sheet: Int) -> Int {
        guard let things = Self.belongs[name.label] else { return 0 }
        let others = Set(Self.belongs.values.joined()).subtracting(things)
        let walls = sheets[sheet].flatMap { levels.all[$0].walls }.map { home.walls[$0] }
        return home.objects.reduce(0) { sum, thing in
            let isGood = things.contains(thing.category)
            guard isGood || (others.contains(thing.category) && thing.category != "chair"),
                  (thing.center - name.center).length < Limits.nameReach, sheetsOfThing(thing) == [sheet],
                  !walls.contains(where: { Self.crosses(name.center, thing.center, $0.from, $0.to) })
            else { return sum }
            return sum + (isGood ? 1 : -1)
        }
    }

    private static func crosses(_ a: PlanPoint, _ b: PlanPoint, _ from: PlanPoint, _ to: PlanPoint) -> Bool {
        func side(_ p: PlanPoint, _ q: PlanPoint, _ r: PlanPoint) -> Bool { (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) > 0 }
        return side(a, b, from) != side(a, b, to) && side(from, to, a) != side(from, to, b)
    }

    /// By RoomPlan's own number, if its numbers go with these floors.
    private func sheetByNumber(_ name: ScannedHome.Name) -> Int? {
        guard Set(home.names.map(\.story)).count > 1 else { return nil }
        let numbers = sheets.map { sheet in number(of: sheet.flatMap { levels.all[$0].walls }) }
        return Set(numbers).count == numbers.count ? numbers.firstIndex(of: name.story) : nil
    }

    /// The number most of these walls have.
    private func number(of walls: [Int]) -> Int? {
        var lengths: [Int: Double] = [:]
        for wall in walls { lengths[home.walls[wall].story, default: 0] += home.walls[wall].length }
        return lengths.max { $0.value < $1.value }?.key
    }

    /// Only when RoomPlan has given different numbers at all.
    private func agreesWithRoomPlan(_ walls: [[Int]]) -> Bool {
        guard Set(home.walls.map(\.story)).count > 1 else { return true }
        let numbers = sheets.map { sheet in number(of: sheet.flatMap { levels.all[$0].walls }) }
        let single = walls.indices.filter { walls[$0].count == 1 }
        let length = single.reduce(0) { $0 + home.walls[$1].length }
        let same = single.filter { numbers[walls[$0][0]] == home.walls[$0].story }.reduce(0) { $0 + home.walls[$1].length }
        return same >= 0.85 * length
    }
}

// MARK: - What walls shut in

/// The ground that is shut in by some walls, in squares. A square is inside when one sees a wall from it in most directions, so
/// that it holds also where a wall was never seen, and in a home that is not a rectangle.
nonisolated struct FloorCover {
    nonisolated struct Place: Equatable {
        /// Metres. Larger only where a home would be more squares than it is worth counting.
        var side = 0.5
        var low: PlanPoint
        var columns: Int
        var rows: Int

        init(around points: [PlanPoint]) {
            low = points.lowest ?? PlanPoint(x: 0, y: 0)
            let size = (points.highest ?? low) - low
            while (size.x / side) * (size.y / side) > 6000 { side *= 1.5 }
            (columns, rows) = (max(Int((size.x / side).rounded(.up)), 1), max(Int((size.y / side).rounded(.up)), 1))
        }

        func middle(_ index: Int) -> PlanPoint {
            PlanPoint(x: low.x + (Double(index % columns) + 0.5) * side, y: low.y + (Double(index / columns) + 0.5) * side)
        }

        func index(_ point: PlanPoint) -> Int? {
            let (column, row) = (((point.x - low.x) / side).rounded(.down), ((point.y - low.y) / side).rounded(.down))
            guard column >= 0, row >= 0, column < Double(columns), row < Double(rows) else { return nil }
            return Int(row) * columns + Int(column)
        }
    }

    /// Of sixteen directions. Straight outside a wall it is at most eight, and in the corner of an L about ten.
    static let shutIn = 11
    /// Metres. A wall farther away than this shuts nothing in.
    static let sight = 15.0
    private static let ways = (0..<16).map { way in
        // A little askew, so that no way runs along a wall.
        let angle = (Double(way) + 0.37) * .pi / 8
        return PlanPoint(x: cos(angle), y: sin(angle))
    }

    let place: Place
    private(set) var squares: [Bool]
    var area: Double { Double(squares.count { $0 }) * place.side * place.side }

    init(_ place: Place, walls: [(from: PlanPoint, to: PlanPoint)], floors: [[PlanPoint]]) {
        self.place = place
        squares = (0..<place.columns * place.rows).map { index in
            guard !walls.isEmpty || !floors.isEmpty else { return false }
            let point = place.middle(index)
            return floors.contains { Self.isInside($0, point) } || Self.isShutIn(point, by: walls)
        }
    }

    static func isShutIn(_ point: PlanPoint, by walls: [(from: PlanPoint, to: PlanPoint)]) -> Bool {
        guard walls.count > 1 else { return false }
        var seen = 0
        for (count, way) in ways.enumerated() {
            if walls.contains(where: { meets(point, way, $0.from, $0.to) }) { seen += 1 }
            if seen + 15 - count < shutIn { return false }
        }
        return seen >= shutIn
    }

    init(_ place: Place, walls: [ScannedHome.Upright], floors: [[PlanPoint]]) {
        self.init(place, walls: walls.map { ($0.from, $0.to) }, floors: floors)
    }

    func covers(_ point: PlanPoint) -> Bool { place.index(point).map { squares[$0] } ?? false }

    /// Square metres that lie in both. They have to be of the same place.
    func shared(with other: FloorCover) -> Double {
        Double(zip(squares, other.squares).count { $0 && $1 }) * place.side * place.side
    }

    private static func meets(_ point: PlanPoint, _ way: PlanPoint, _ from: PlanPoint, _ to: PlanPoint) -> Bool {
        let run = to - from, there = from - point
        let across = way.x * run.y - way.y * run.x
        guard abs(across) > 1e-9 else { return false }
        let distance = (there.x * run.y - there.y * run.x) / across, along = (there.x * way.y - there.y * way.x) / across
        return distance > 0 && distance < sight && along >= 0 && along <= 1
    }

    static func isInside(_ outline: [PlanPoint], _ point: PlanPoint) -> Bool {
        var isInside = false
        for index in outline.indices {
            let (a, b) = (outline[index], outline[(index + 1) % outline.count])
            if (a.y > point.y) != (b.y > point.y), point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x { isInside.toggle() }
        }
        return isInside
    }
}

nonisolated extension ScannedHome {
    /// Every number is one that a home can have. Without that nothing can be said about its floors.
    fileprivate var isMeasured: Bool {
        (walls + doors + windows + openings).allSatisfy { $0.from.isMeasured && $0.to.isMeasured && $0.bottom.isMeasured && $0.top.isMeasured }
            && objects.allSatisfy { $0.corners.allSatisfy(\.isMeasured) && $0.bottom.isMeasured && $0.top.isMeasured }
            && floors.allSatisfy { $0.outline.allSatisfy(\.isMeasured) && $0.height.isMeasured }
            && names.allSatisfy { $0.center.isMeasured && $0.height.isMeasured }
    }
}

nonisolated extension Double {
    /// Within a kilometre from where the scan began. Also false for what is not a number.
    var isMeasured: Bool { abs(self) < 1000 }
}

nonisolated extension PlanPoint {
    var isMeasured: Bool { x.isMeasured && y.isMeasured }
}

nonisolated extension [PlanPoint] {
    fileprivate var lowest: PlanPoint? { isEmpty ? nil : PlanPoint(x: map(\.x).min()!, y: map(\.y).min()!) }
    fileprivate var highest: PlanPoint? { isEmpty ? nil : PlanPoint(x: map(\.x).max()!, y: map(\.y).max()!) }
}

import Foundation

// Made-up homes with one floor, and a scan of some of their rooms as RoomPlan would give it: in a direction and with a middle of its
// own, a few centimetres wrong, and with a wall or a door missing here and there.

typealias P = PlanPoint

/// The same numbers every time.
struct Dice {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58476D1CE4E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D049BB133111EB
        return mixed ^ (mixed >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * unit() }
    mutating func hit(_ chance: Double) -> Bool { unit() < chance }
    mutating func gauss(_ spread: Double) -> Double { spread * (-2 * log(max(unit(), 1e-12))).squareRoot() * cos(2 * .pi * unit()) }
}

struct Room {
    var name: String
    var x, y, w, h: Double
    var middle: P { P(x: x + w / 2, y: y + h / 2) }
    var corners: [P] { [P(x: x, y: y), P(x: x + w, y: y), P(x: x + w, y: y + h), P(x: x, y: y + h)] }
}

struct Home {
    var name: String
    var rooms: [Room]
    /// A door between two rooms, or a window when there is only one. Along the wall they have in common, 0 to 1.
    var openings: [(kind: MeasuredOpening.Kind, rooms: [Int], at: P, along: P, width: Double)] = []

    /// `doors` are pairs of rooms and where along their wall the door is.
    init(_ name: String, _ rooms: [Room], doors: [(Int, Int, Double)], windows: [(room: Int, side: Int, at: Double, width: Double)]) {
        (self.name, self.rooms) = (name, rooms)
        for (one, other, at) in doors {
            let (a, b) = (rooms[one], rooms[other])
            // The wall between them stands up the page or runs along it.
            if abs(a.x + a.w - b.x) < 0.01 || abs(b.x + b.w - a.x) < 0.01 {
                let (low, high) = (max(a.y, b.y), min(a.y + a.h, b.y + b.h))
                openings.append((.door, [one, other], P(x: max(a.x, b.x), y: low + (high - low) * at), P(x: 0, y: 1), 0.8))
            } else {
                let (low, high) = (max(a.x, b.x), min(a.x + a.w, b.x + b.w))
                openings.append((.door, [one, other], P(x: low + (high - low) * at, y: max(a.y, b.y)), P(x: 1, y: 0), 0.8))
            }
        }
        for window in windows {
            let corners = rooms[window.room].corners, (from, to) = (corners[window.side], corners[(window.side + 1) % 4])
            openings.append((.window, [window.room], from + (to - from) * window.at, (to - from) * (1 / (to - from).length), window.width))
        }
    }

    /// What somebody finds who walks through these rooms.
    func scan(_ seen: [Int], turned: Double, from start: P, _ dice: inout Dice, noise: Double = 0.025, misses: Double = 0.04) -> ScanPlan {
        let (cos, sin) = (cos(turned * .pi / 180), sin(turned * .pi / 180)), scale = 1 + dice.gauss(0.005)
        func there(_ point: P) -> P {
            let point = (point - start) * scale
            return P(x: point.x * cos - point.y * sin, y: point.x * sin + point.y * cos)
        }
        var walls: [MeasuredWall] = [], found: [(P, P)] = []
        for room in seen {
            let corners = rooms[room].corners
            for side in 0..<4 {
                let (from, to) = (corners[side], corners[(side + 1) % 4])
                // One wall for both its sides.
                if found.contains(where: { (($0 - from).length < 0.01 && ($1 - to).length < 0.01) || (($0 - to).length < 0.01 && ($1 - from).length < 0.01) }) { continue }
                found.append((from, to))
                guard !dice.hit(misses) else { continue }
                let across = P(x: -(to - from).y, y: (to - from).x) * (dice.gauss(noise) / (to - from).length)
                let (a, b) = (there(from + across), there(to + across))
                walls.append(MeasuredWall(center: (a + b) * 0.5, direction: b - a, length: (b - a).length, thickness: nil))
            }
        }
        var measured: [MeasuredOpening] = []
        for opening in openings where opening.rooms.contains(where: seen.contains) && !dice.hit(misses) {
            measured.append(MeasuredOpening(kind: opening.kind, center: there(opening.at + opening.along * dice.gauss(0.04)), width: opening.width, direction: there(opening.along) - there(P(x: 0, y: 0))))
        }
        // The floor of every room, joined where they meet. For the check the box round them is enough when they fill it.
        let boxes = seen.map { rooms[$0] }
        let (low, high) = (P(x: boxes.map(\.x).min()!, y: boxes.map(\.y).min()!), P(x: boxes.map { $0.x + $0.w }.max()!, y: boxes.map { $0.y + $0.h }.max()!))
        let isFull = abs(boxes.reduce(0) { $0 + $1.w * $1.h } - (high.x - low.x) * (high.y - low.y)) < 0.5
        return ScanPlan(
            walls: walls, openings: measured, rooms: seen.map { .init(name: rooms[$0].name, center: there(rooms[$0].middle)) }, objects: [],
            floor: isFull ? [low, P(x: high.x, y: low.y), high, P(x: low.x, y: high.y)].map(there) : nil
        )
    }

    /// Mirrored, as no home is but a wrong joining could make it.
    var mirrored: Home {
        var home = self
        for index in rooms.indices { home.rooms[index].x = -rooms[index].x - rooms[index].w }
        for index in openings.indices { (home.openings[index].at.x, home.openings[index].along.x) = (-openings[index].at.x, -openings[index].along.x) }
        return home
    }
}

let flat = Home("flat", [
    Room(name: "Hall", x: 3.5, y: 0, w: 2, h: 4), Room(name: "Kök", x: 0, y: 0, w: 3.5, h: 4), Room(name: "Vardagsrum", x: 0, y: 4, w: 5.5, h: 4.2),
    Room(name: "Sovrum", x: 5.5, y: 4, w: 3.4, h: 4.2), Room(name: "Badrum", x: 5.5, y: 0, w: 2, h: 2.4),
], doors: [(0, 1, 0.6), (0, 2, 0.5), (2, 3, 0.3), (0, 4, 0.5)], windows: [(1, 0, 0.5, 1.2), (2, 2, 0.4, 2), (3, 1, 0.6, 1.4), (1, 3, 0.4, 0.9)])

let villa = Home("villa", [
    Room(name: "Hall", x: 4.2, y: 4.6, w: 2.6, h: 5), Room(name: "Vardagsrum", x: 0, y: 0, w: 5, h: 4.6), Room(name: "Matplats", x: 5, y: 0, w: 4.4, h: 4.6),
    Room(name: "Sovrum", x: 9.4, y: 0, w: 4, h: 4.6), Room(name: "Kök", x: 6.8, y: 4.6, w: 3.2, h: 5), Room(name: "Tvättstuga", x: 10, y: 4.6, w: 3.4, h: 2.6),
    Room(name: "Badrum", x: 10, y: 7.2, w: 3.4, h: 2.4), Room(name: "Sovrum", x: 0, y: 4.6, w: 4.2, h: 5),
], doors: [(0, 1, 0.4), (1, 2, 0.5), (2, 3, 0.5), (2, 0, 0.6), (0, 4, 0.5), (4, 5, 0.5), (4, 6, 0.5), (0, 7, 0.4)],
   windows: [(1, 0, 0.3, 1.6), (1, 3, 0.5, 1.2), (2, 0, 0.6, 1.8), (3, 1, 0.4, 1.4), (4, 2, 0.5, 1.2), (6, 1, 0.5, 0.6), (7, 3, 0.6, 1.3)])

/// Ten equal rooms along a corridor.
let hotel = Home("hotel", [Room(name: "Hall", x: 0, y: 4, w: 15, h: 1.5)]
    + (0..<5).map { Room(name: "Sovrum", x: Double($0) * 3, y: 0, w: 3, h: 4) } + (0..<5).map { Room(name: "Sovrum", x: Double($0) * 3, y: 5.5, w: 3, h: 4) },
    doors: (1...10).map { (0, $0, 0.7) }, windows: (1...5).map { ($0, 0, 0.5, 1.2) } + (6...10).map { ($0, 2, 0.5, 1.2) })

/// Twenty rooms, none like another.
let large: Home = {
    let wide: [Double] = [3.1, 4.2, 2.6, 3.7, 4.6], deep: [Double] = [3.4, 4.1, 2.9, 3.8]
    var rooms: [Room] = [], doors: [(Int, Int, Double)] = [], windows: [(Int, Int, Double, Double)] = []
    for index in 0..<20 {
        let (column, row) = (index % 5, index / 5)
        let x: Double = wide.prefix(column).reduce(0, +), y: Double = deep.prefix(row).reduce(0, +)
        rooms.append(Room(name: "Rum", x: x, y: y, w: wide[column], h: deep[row]))
        let along = 0.25 + Double(index * 7 % 11) * 0.05
        if column < 4 { doors.append((index, index + 1, along)) }
        if column == 0, row < 3 { doors.append((index, index + 5, along)) }
        if row == 0 { windows.append((index, 0, 0.3 + Double(column) * 0.08, 1 + Double(column) * 0.15)) }
        if row == 3 { windows.append((index, 2, 0.35, 0.9 + Double(column) * 0.2)) }
    }
    return Home("large", rooms, doors: doors, windows: windows)
}()

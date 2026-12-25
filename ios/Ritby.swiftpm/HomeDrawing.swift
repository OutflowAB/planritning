import SwiftUI

/// A home as a model that stands on the table, as a plan that lies on a sheet, and everything in between:
/// `lying` is 0 for the model and 1 for the plan. On the way the eye goes up over the home until it looks
/// straight down, so the walls end up exactly where the plan has them.
struct HomeDrawing: View {
    let home: HomeModel
    /// How far the model is turned on the table.
    var turn = Angle.degrees(45)
    var lying = 0.0
    /// So small that only the walls can be made out.
    var isSmall = false

    var body: some View {
        Drawing(home: home, isSmall: isSmall, turn: turn.radians, lying: lying)
            .accessibilityHidden(true)
    }
}

private struct Drawing: View, Animatable {
    let home: HomeModel
    let isSmall: Bool
    var turn: Double
    var lying: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(turn, lying) }
        set { (turn, lying) = (newValue.first, newValue.second) }
    }

    /// The model may reach outside the place it has on the way down, and is not to be cut off there.
    private static let bleed = 80.0

    var body: some View {
        Canvas { context, size in
            var context = context
            context.translateBy(x: Self.bleed, y: Self.bleed)
            draw(context, CGSize(width: size.width - 2 * Self.bleed, height: size.height - 2 * Self.bleed))
        }
        .padding(-Self.bleed)
        .allowsHitTesting(false)
    }

    private static let amber = (red: 1.0, green: 0.808, blue: 0.561)
    private static let ink = (red: 0.078, green: 0.129, blue: 0.11)

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let turn = turn * (1 - lying)
        let (cosine, sine) = (cos(turn), sin(turn))
        let up = Angle.degrees(33 + 57 * lying).radians
        let (flat, tall) = (sin(up), cos(up))
        // As a model it has room to turn round without growing or shrinking.
        let whole = min(size.width / max(home.size.x, 0.5), size.height / max(home.size.y, 0.5))
        let turning = min(size.width / max(home.size.length, 0.5), size.height / max(home.size.length * flat + tall, 0.5))
        let scale = turning + (whole - turning) * lying
        let middle = home.middle

        func place(_ point: PlanPoint, _ height: Double = 0) -> CGPoint {
            let (x, y) = (point.x - middle.x, point.y - middle.y)
            return CGPoint(
                x: size.width / 2 + (x * cosine - y * sine) * scale,
                y: size.height / 2 + ((x * sine + y * cosine) * flat - height * tall) * scale
            )
        }
        func shape(_ corners: [PlanPoint], _ height: Double = 0) -> Path {
            var path = Path()
            path.addLines(corners.map { place($0, height) })
            path.closeSubpath()
            return path
        }

        let details = isSmall ? 0 : Self.eased((lying - 0.8) / 0.2)
        let asInk = Self.eased((lying - 0.35) / 0.6)
        let edge = Color(red: Self.amber.red, green: Self.amber.green, blue: Self.amber.blue).opacity(0.85 * (1 - asInk))
        let dark = Color(red: Self.ink.red, green: Self.ink.green, blue: Self.ink.blue)

        if home.floor.count > 2 {
            context.fill(shape(home.floor), with: .color(.white.opacity(lying)))
            context.fill(shape(home.floor), with: .color(Color(red: 1, green: 0.769, blue: 0.478).opacity(0.1 * (1 - lying))))
            for gap in home.gaps { context.fill(shape(gap), with: .color(.white.opacity(lying))) }
        }
        if details > 0 {
            var context = context
            context.opacity = details
            for gap in home.gaps where home.floor.count > 2 {
                // The floor goes on through a doorway, with a line where the wall would have been.
                for (a, b) in [(gap[0], gap[1]), (gap[2], gap[3])] {
                    var sill = Path()
                    sill.addLines([place(a), place(b)])
                    context.stroke(sill, with: .color(dark.opacity(0.25)), lineWidth: 0.6)
                }
            }
            for thing in home.objects { fixture(thing, context, place: place, scale: scale, colour: dark.opacity(0.42)) }
        }

        for index in home.order(along: PlanPoint(x: -sine, y: -cosine)) {
            let block = home.blocks[index]
            for corner in 0..<4 {
                let (a, b) = (block.corners[corner], block.corners[(corner + 1) % 4])
                let opposite = block.corners[(corner + 2) % 4]
                let run = b - a
                guard run.length > 0 else { continue }
                var out = PlanPoint(x: run.y, y: -run.x) * (1 / run.length)
                if out.dot(opposite - a) > 0 { out = out * -1 }
                // Only the sides that are turned this way are seen, and none of them from right above.
                guard out.x * sine + out.y * cosine > 0.001, tall > 0.001 else { continue }
                // The light comes from the right, as on the table.
                let light = (1 + out.x * cosine - out.y * sine) / 2
                var side = Path()
                side.addLines([place(a), place(b), place(b, block.height), place(a, block.height)])
                side.closeSubpath()
                context.fill(side, with: .color(Self.mix((0.169, 0.141, 0.11), (0.322, 0.247, 0.169), light, to: asInk)))
                context.stroke(side, with: .color(edge), style: StrokeStyle(lineWidth: 0.8, lineJoin: .round))
            }
            let top = shape(block.corners, block.height)
            if block.isWindow {
                context.fill(top, with: .color(Self.mix((0.486, 0.365, 0.231), (0.486, 0.365, 0.231), 0, to: 0)))
                context.fill(top, with: .color(.white.opacity(asInk)))
                context.stroke(top, with: .color(dark.opacity(asInk)), lineWidth: 0.8)
            } else {
                context.fill(top, with: .color(Self.mix((0.486, 0.365, 0.231), (0.486, 0.365, 0.231), 0, to: asInk)))
            }
            context.stroke(top, with: .color(edge), style: StrokeStyle(lineWidth: 0.8, lineJoin: .round))
        }

        guard details > 0 else { return }
        var context = context
        context.opacity = details
        for door in home.doors {
            let (hinge, closed, open) = (place(door.hinge), place(door.closed), place(door.open))
            var swing = Path()
            let radius = hypot(closed.x - hinge.x, closed.y - hinge.y)
            let start = atan2(closed.y - hinge.y, closed.x - hinge.x)
            swing.addArc(center: hinge, radius: radius, startAngle: .radians(start), endAngle: .radians(start - .pi / 2), clockwise: true)
            context.stroke(swing, with: .color(dark.opacity(0.45)), lineWidth: 0.7)
            var leaf = Path()
            leaf.addLines([hinge, open])
            context.stroke(leaf, with: .color(dark), lineWidth: 1.2)
        }
        // A name in a small bathroom gives way for the toilet, as it does on the web.
        let inTheWay = home.blocks.map { shape($0.corners, 0).boundingRect } + home.objects.filter { Self.fixtures.contains($0.category) }.map { thing in
            let (middle, angle) = (place(thing.center), Angle.degrees(thing.rotation).radians)
            let (wide, deep) = (thing.width * scale, thing.depth * scale)
            let size = CGSize(width: abs(cos(angle)) * wide + abs(sin(angle)) * deep, height: abs(sin(angle)) * wide + abs(cos(angle)) * deep)
            return CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
        }
        for room in home.rooms {
            let name = context.resolve(Text(room.name.uppercased())
                .font(.system(size: 7.5, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(dark))
            let size = name.measure(in: CGSize(width: 400, height: 40))
            let middle = place(room.center)
            let spot = Self.steps.lazy.map { CGPoint(x: middle.x + $0.x * scale, y: middle.y + $0.y * scale) }.first { spot in
                let words = CGRect(x: spot.x - size.width / 2, y: spot.y - size.height / 2, width: size.width, height: size.height).insetBy(dx: -1.5, dy: 0)
                return !inTheWay.contains { $0.intersects(words) }
            }
            context.draw(name, at: spot ?? middle)
        }
    }

    /// Where a name may move to, in metres and the nearest first.
    private static let steps: [CGPoint] = stride(from: -0.8, through: 0.8, by: 0.2)
        .flatMap { x in stride(from: -0.8, through: 0.8, by: 0.2).map { CGPoint(x: x, y: $0) } }
        .sorted { hypot($0.x, $0.y) < hypot($1.x, $1.y) }

    private static let fixtures: Set = [
        "toilet", "bathtub", "sink", "stove", "refrigerator", "dishwasher", "washerDryer", "oven", "storage", "fireplace", "stairs",
    ]

    /// What is built into a kitchen and a bathroom, as thin lines. Loose furniture is not on a plan.
    private func fixture(
        _ thing: ScanPlan.Object, _ context: GraphicsContext,
        place: (PlanPoint, Double) -> CGPoint, scale: Double, colour: Color
    ) {
        var context = context
        let middle = place(thing.center, 0)
        context.translateBy(x: middle.x, y: middle.y)
        context.rotate(by: .degrees(thing.rotation))
        let (wide, deep) = (thing.width * scale, thing.depth * scale)
        let box = CGRect(x: -wide / 2, y: -deep / 2, width: wide, height: deep)
        func line(_ path: Path) { context.stroke(path, with: .color(colour), lineWidth: 0.7) }
        switch thing.category {
        case "toilet":
            line(Path(CGRect(x: box.minX, y: box.minY, width: wide, height: deep * 0.28)))
            line(Path(ellipseIn: CGRect(x: box.minX + wide * 0.08, y: box.minY + deep * 0.28, width: wide * 0.84, height: deep * 0.72)))
        case "bathtub":
            line(Path(box))
            line(Path(roundedRect: box.insetBy(dx: min(wide, deep) * 0.12, dy: min(wide, deep) * 0.12), cornerRadius: min(wide, deep) * 0.3))
        case "sink":
            line(Path(box))
            line(Path(roundedRect: box.insetBy(dx: wide * 0.16, dy: deep * 0.2), cornerRadius: min(wide, deep) * 0.14))
        case "stove":
            line(Path(box))
            let ring = min(wide, deep) * 0.28
            for (x, y) in [(-0.23, -0.23), (0.23, -0.23), (-0.23, 0.23), (0.23, 0.23)] {
                line(Path(ellipseIn: CGRect(x: x * wide - ring / 2, y: y * deep - ring / 2, width: ring, height: ring)))
            }
        case "refrigerator", "dishwasher", "washerDryer", "oven", "storage", "fireplace", "stairs":
            line(Path(box))
        default:
            break
        }
    }

    private static func eased(_ part: Double) -> Double {
        let part = min(max(part, 0), 1)
        return part * part * (3 - 2 * part)
    }

    private typealias Paint = (Double, Double, Double)

    /// Between two colours of the model, and from there to the ink of the plan.
    private static func mix(_ one: Paint, _ other: Paint, _ part: Double, to asInk: Double) -> Color {
        func between(_ a: Double, _ b: Double, _ ink: Double) -> Double {
            let here = a + (b - a) * part
            return here + (ink - here) * asInk
        }
        return Color(red: between(one.0, other.0, ink.red), green: between(one.1, other.1, ink.green), blue: between(one.2, other.2, ink.blue))
    }
}

/// The home on the first page. When the app is opened it lies there as a plan and gets up. Then it turns slowly to and fro, and
/// with a finger, which it glides on from. Any home will do; this is the one on the web.
struct ShownHome: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var lying = 1.0
    @State private var began = Date.now
    /// Where the last finger left it, how fast, and when.
    @State private var left = (turn: 0.0, speed: 0.0, at: Date.distantPast)
    @GestureState private var pulled: Double?

    var body: some View {
        TimelineView(.animation(minimumInterval: pulled == nil ? 1 / 60 : nil, paused: reducesMotion || scenePhase != .active)) { time in
            let aside = reducesMotion ? 0 : sin(time.date.timeIntervalSince(began) / 7) * 24
            HomeDrawing(home: Self.home, turn: .degrees(45 + aside + turned(at: time.date) + (pulled ?? 0)), lying: reducesMotion ? 0 : lying)
        }
        // Flat it takes more room than when it stands.
        .scaleEffect(1 - 0.3 * lying)
        .background { shadow }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 6)
                .updating($pulled) { drag, pulled, _ in pulled = -drag.translation.width * Self.perPoint }
                .onEnded { drag in
                    let speed = min(max(-drag.velocity.width * Self.perPoint, -500), 500)
                    left = (turned(at: .now) - drag.translation.width * Self.perPoint, speed, .now)
                }
        )
        .onAppear {
            guard lying == 1, !reducesMotion else { return }
            began = .now
            withAnimation(.timingCurve(0.4, 0, 0.15, 1, duration: 1.1).delay(0.15)) { lying = 0 }
        }
        .accessibilityHidden(true)
    }

    private static let perPoint = 0.45

    /// It glides on for about a second after the finger has let go.
    private func turned(at time: Date) -> Double {
        let gone = max(0, time.timeIntervalSince(left.at))
        return left.turn + left.speed * 0.32 * (1 - exp(-gone / 0.32))
    }

    /// What makes it stand on the table and not float over it.
    private var shadow: some View {
        EllipticalGradient(
            stops: [.init(color: .black.opacity(0.62), location: 0), .init(color: .black.opacity(0.34), location: 0.55), .init(color: .clear, location: 1)],
            startRadiusFraction: 0, endRadiusFraction: 0.5
        )
        .aspectRatio(1.75, contentMode: .fit)
        .offset(y: 26)
        .opacity(1 - lying)
    }

    private static let home: HomeModel = {
        func wall(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ thickness: Double) -> ScanPlan.Wall {
            .init(start: PlanPoint(x: x1, y: y1), end: PlanPoint(x: x2, y: y2), thickness: thickness)
        }
        let (outer, inner) = (0.24, 0.15)
        return HomeModel(ScanPlan(
            walls: [
                wall(0, 0, 9.6, 0, outer), wall(9.6, 0, 9.6, 9, outer), wall(0, 9, 9.6, 9, outer), wall(0, 0, 0, 9, outer),
                wall(4.55, 0, 4.55, 4.9, inner), wall(4.55, 3.15, 9.6, 3.15, inner), wall(0, 4.95, 9.6, 4.95, inner),
                wall(3.65, 4.95, 3.65, 9, inner), wall(6.65, 4.95, 6.65, 9, inner),
            ],
            doors: [
                .init(wall: 0, offset: 1.55, width: 0.85), .init(wall: 1, offset: 3.6, width: 0.85),
                .init(wall: 6, offset: 2.6, width: 0.8), .init(wall: 6, offset: 5.05, width: 0.8), .init(wall: 6, offset: 7.25, width: 0.8),
            ],
            windows: [
                .init(wall: 0, offset: 2.6, width: 1.3), .init(wall: 0, offset: 5.35, width: 2.2), .init(wall: 2, offset: 4.75, width: 1.4),
                .init(wall: 3, offset: 0.75, width: 1.45), .init(wall: 3, offset: 3.35, width: 1), .init(wall: 3, offset: 6, width: 1.9),
            ],
            openings: [
                .init(wall: 4, offset: 1.35, width: 1.45), .init(wall: 4, offset: 3.5, width: 1), .init(wall: 5, offset: 0.95, width: 1),
            ],
            rooms: [],
            objects: [],
            floor: [PlanPoint(x: 0, y: 0), PlanPoint(x: 9.6, y: 0), PlanPoint(x: 9.6, y: 9), PlanPoint(x: 0, y: 9)]
        ))
    }()
}

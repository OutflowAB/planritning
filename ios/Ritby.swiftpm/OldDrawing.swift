import SwiftUI

/// The paper on the first page of a phone that cannot scan: an old drawing, a light that goes down over it, and under the light it is
/// the new plan. It lies still for a while each way, and the light can be taken with a finger.
struct ShownPaper: View {
    /// What a finger does to the light. It goes on from where it was let go.
    private struct Held { var part: Double, at: Date }

    let office: String?
    @State private var began = Date.now
    @State private var held: Held?
    @State private var from: Double?
    @State private var pictures: (old: UIImage, new: UIImage)?
    @Environment(\.officeLogo) private var logo
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.scenePhase) private var scenePhase

    /// How long the old one is looked at, the light on its way down, the new one, and the way up again.
    private static let times = (old: 1.6, down: 1.9, new: 4.2, up: 1.3)
    private static let round = times.old + times.down + times.new + times.up

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reducesMotion || from != nil || scenePhase != .active)) { time in
            GeometryReader { place in
                let part = part(at: time.date)
                ZStack {
                    if let pictures { OldAndNew(old: pictures.old, new: pictures.new, part: part) } else { PaperFace(wide: place.size.width) }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { drag in
                            let start = from ?? part
                            from = start
                            held = Held(part: min(1, max(0, start + drag.translation.height / max(place.size.height, 1))), at: .now)
                        }
                        .onEnded { _ in
                            from = nil
                            held?.at = .now
                        }
                )
            }
        }
        .aspectRatio(PlanSheet.shape, contentMode: .fit)
        .task(id: logo) {
            pictures = (Self.picture(of: OldDrawing(home: Self.home)), Self.picture(of: newSheet))
        }
        .accessibilityHidden(true)
    }

    /// 0 is all old, 1 is all new. With Reduce Motion the light stands still in the middle, where one sees both.
    private func part(at time: Date) -> Double {
        if reducesMotion { return held?.part ?? 0.52 }
        guard let held else { return Self.part(after: time.timeIntervalSince(began)) }
        if from != nil { return held.part }
        // From where the finger left it the light goes on down, and then everything goes on as before.
        let gone = time.timeIntervalSince(held.at), left = Self.times.down * (1 - held.part)
        if gone < left { return held.part + (1 - held.part) * Self.eased(gone / left) }
        return Self.part(after: Self.times.old + Self.times.down + gone - left)
    }

    private static func part(after seconds: Double) -> Double {
        let now = max(0, seconds).truncatingRemainder(dividingBy: round)
        if now < times.old { return 0 }
        if now < times.old + times.down { return eased((now - times.old) / times.down) }
        if now < round - times.up { return 1 }
        return 1 - eased((now - round + times.up) / times.up)
    }

    private static func eased(_ part: Double) -> Double { part * part * (3 - 2 * part) }

    private var newSheet: some View {
        PlanSheet(page: SheetOnPage(home: Self.home), address: "Ekvägen 12", office: office, comesUp: false).environment(\.officeLogo, logo)
    }

    /// Drawn once each, and from then on only moved: that is what lets the light go so evenly.
    private static func picture(of sheet: some View) -> UIImage {
        let renderer = ImageRenderer(content: sheet.frame(width: 300, height: 300 / PlanSheet.shape))
        renderer.scale = 3
        return renderer.uiImage ?? UIImage()
    }

    static let home: HomeModel = {
        var home = ShownHome.home
        func room(_ name: String, _ x: Double, _ y: Double) -> ScanPlan.Room { .init(name: name, center: PlanPoint(x: x, y: y)) }
        home.rooms = [room("Vardagsrum", 2.25, 2.5), room("Kök", 7.1, 1.6), room("Hall", 7.1, 3.62), room("Sovrum", 1.8, 7), room("Bad", 5.15, 7), room("Sovrum", 8.15, 7)]
        return home
    }()
}

/// The same home as somebody drew it with pen and ruler: thin lines that go a little too far at the corners, a wash of colour in the walls,
/// measures along the sides, and paper that has been folded and has lain in an archive. Laid out as `PlanSheet`, so that the walls of
/// the one lie on the walls of the other.
struct OldDrawing: View {
    let home: HomeModel
    var address = "Ekvägen 12"

    var body: some View {
        Canvas { context, size in draw(context, size) }
            .aspectRatio(PlanSheet.shape, contentMode: .fit)
    }

    private static let ink = Color(red: 0.19, green: 0.16, blue: 0.14)
    private static func hand(_ size: Double) -> Font { .custom("BradleyHandITCTT-Bold", fixedSize: size) }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let wide = size.width, whole = CGRect(origin: .zero, size: size)
        paper(context, whole)

        // The same place on the paper as the plan has in `PlanSheet`.
        let place = CGRect(x: wide * 0.11, y: wide * 0.13, width: wide * 0.78, height: size.height - wide * (0.13 + 0.05 + 0.13 + 0.075))
        let scale = min(place.width / home.size.x, place.height / home.size.y)
        func at(_ point: PlanPoint) -> CGPoint {
            CGPoint(x: place.midX + (point.x - home.middle.x) * scale, y: place.midY + (point.y - home.middle.y) * scale)
        }
        let line = wide * 0.0021

        // The walls: the wash first, a little uneven, and the ink over it.
        for (index, block) in home.blocks.enumerated() {
            let corners = block.corners.map(at)
            var shape = Path()
            shape.addLines(corners)
            shape.closeSubpath()
            if !block.isWindow {
                context.fill(shape, with: .color(Color(red: 0.72, green: 0.36, blue: 0.29).opacity(0.34 + 0.08 * Self.chance(index))))
            }
            for side in 0..<4 {
                let (a, b) = (corners[side], corners[(side + 1) % 4])
                let long = hypot(b.x - a.x, b.y - a.y)
                guard long > 0 else { continue }
                // The pen goes on past the corner.
                let over = (block.isWindow ? 0 : wide * 0.005) * Self.chance(index * 4 + side) / long
                var stroke = Path()
                stroke.move(to: CGPoint(x: a.x - (b.x - a.x) * over, y: a.y - (b.y - a.y) * over))
                stroke.addLine(to: CGPoint(x: b.x + (b.x - a.x) * over, y: b.y + (b.y - a.y) * over))
                context.stroke(stroke, with: .color(Self.ink.opacity(0.75 + 0.2 * Self.chance(index + side * 7))), style: StrokeStyle(lineWidth: line, lineCap: .round))
            }
            if block.isWindow {
                // The glass, in the middle of the wall.
                var glass = Path()
                glass.move(to: Self.middle(corners[0], corners[3]))
                glass.addLine(to: Self.middle(corners[1], corners[2]))
                context.stroke(glass, with: .color(Self.ink.opacity(0.8)), lineWidth: line)
            }
        }
        for door in home.doors {
            let (hinge, closed, open) = (at(door.hinge), at(door.closed), at(door.open))
            let start = atan2(closed.y - hinge.y, closed.x - hinge.x)
            var swing = Path()
            swing.addArc(center: hinge, radius: hypot(closed.x - hinge.x, closed.y - hinge.y), startAngle: .radians(start), endAngle: .radians(start - .pi / 2), clockwise: true)
            swing.addLine(to: hinge)
            _ = open
            context.stroke(swing, with: .color(Self.ink.opacity(0.7)), lineWidth: line * 0.8)
        }
        for room in home.rooms { write(room.name.uppercased(), context, at: at(room.center), size: wide * 0.036, tracking: wide * 0.004) }

        measures(context, wide: wide, line: line, at: at)
        write("Bottenplan", context, at: CGPoint(x: wide * 0.09, y: wide * 0.052), size: wide * 0.046, anchor: .leading)
        write("Skala 1:100", context, at: CGPoint(x: wide * 0.91, y: wide * 0.052), size: wide * 0.034, anchor: .trailing)
        write(address, context, at: CGPoint(x: wide * 0.09, y: size.height - wide * 0.115), size: wide * 0.078, anchor: .leading)
        write("Den 14 mars 1934", context, at: CGPoint(x: wide * 0.91, y: size.height - wide * 0.135), size: wide * 0.031, anchor: .trailing)
        signature(context, CGRect(x: wide * 0.7, y: size.height - wide * 0.12, width: wide * 0.2, height: wide * 0.05), line: line)
    }

    private func write(_ words: String, _ context: GraphicsContext, at point: CGPoint, size: Double, tracking: Double = 0, anchor: UnitPoint = .center, turn: Angle = .zero) {
        var context = context
        context.translateBy(x: point.x, y: point.y)
        context.rotate(by: turn)
        context.draw(Text(words).font(Self.hand(size)).tracking(tracking).foregroundStyle(Self.ink.opacity(0.88)), at: .zero, anchor: anchor)
    }

    /// How long and how wide the house is, with a small stroke at each end.
    private func measures(_ context: GraphicsContext, wide: Double, line: Double, at: (PlanPoint) -> CGPoint) {
        let (low, high) = (at(home.low), at(home.high))
        let aside = wide * 0.032, tick = wide * 0.009
        var lines = Path()
        lines.addLines([CGPoint(x: low.x, y: low.y - aside), CGPoint(x: high.x, y: low.y - aside)])
        lines.addLines([CGPoint(x: low.x - aside, y: low.y), CGPoint(x: low.x - aside, y: high.y)])
        for x in [low.x, high.x] {
            lines.addLines([CGPoint(x: x, y: low.y - aside - tick), CGPoint(x: x, y: low.y - aside * 0.3)])
            lines.addLines([CGPoint(x: x - tick * 0.7, y: low.y - aside + tick * 0.7), CGPoint(x: x + tick * 0.7, y: low.y - aside - tick * 0.7)])
        }
        for y in [low.y, high.y] {
            lines.addLines([CGPoint(x: low.x - aside - tick, y: y), CGPoint(x: low.x - aside * 0.3, y: y)])
            lines.addLines([CGPoint(x: low.x - aside + tick * 0.7, y: y - tick * 0.7), CGPoint(x: low.x - aside - tick * 0.7, y: y + tick * 0.7)])
        }
        context.stroke(lines, with: .color(Self.ink.opacity(0.6)), lineWidth: line * 0.7)
        func metres(_ long: Double) -> String { long.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "sv_SE"))) }
        write(metres(home.size.x), context, at: CGPoint(x: (low.x + high.x) / 2, y: low.y - aside - wide * 0.018), size: wide * 0.03)
        write(metres(home.size.y), context, at: CGPoint(x: low.x - aside - wide * 0.018, y: (low.y + high.y) / 2), size: wide * 0.03, turn: .degrees(-90))
    }

    private func signature(_ context: GraphicsContext, _ box: CGRect, line: Double) {
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height) }
        var pen = Path()
        pen.move(to: at(0.02, 0.75))
        pen.addCurve(to: at(0.17, 0.1), control1: at(0.1, 0.7), control2: at(0.2, 0.3))
        pen.addCurve(to: at(0.24, 0.85), control1: at(0.12, 0.1), control2: at(0.14, 0.95))
        pen.addCurve(to: at(0.4, 0.45), control1: at(0.32, 0.75), control2: at(0.33, 0.35))
        pen.addCurve(to: at(0.48, 0.78), control1: at(0.44, 0.55), control2: at(0.38, 0.85))
        pen.addCurve(to: at(0.62, 0.42), control1: at(0.56, 0.72), control2: at(0.55, 0.35))
        pen.addCurve(to: at(0.7, 0.8), control1: at(0.68, 0.5), control2: at(0.6, 0.9))
        pen.addCurve(to: at(1, 0.55), control1: at(0.8, 0.7), control2: at(0.85, 0.5))
        context.stroke(pen, with: .color(Self.ink.opacity(0.75)), style: StrokeStyle(lineWidth: line * 1.1, lineCap: .round, lineJoin: .round))
    }

    /// Yellowed most at the edges and along the folds, where hands and air have been at it.
    private func paper(_ context: GraphicsContext, _ whole: CGRect) {
        let wide = whole.width, dark = Color(red: 0.55, green: 0.39, blue: 0.2)
        var context = context
        context.clip(to: Path(roundedRect: whole, cornerRadius: wide * 0.006))
        context.fill(Path(whole), with: .color(Color(red: 0.925, green: 0.875, blue: 0.765)))
        context.fill(Path(whole), with: .radialGradient(
            Gradient(stops: [.init(color: .clear, location: 0.45), .init(color: dark.opacity(0.2), location: 1)]),
            center: CGPoint(x: whole.midX, y: whole.midY), startRadius: 0, endRadius: whole.height * 0.66
        ))
        for (x, y, far, deep) in [(0.86, 0.1, 0.34, 0.12), (0.06, 0.8, 0.42, 0.1), (0.6, 0.97, 0.3, 0.09)] {
            let middle = CGPoint(x: whole.width * x, y: whole.height * y)
            context.fill(Path(whole), with: .radialGradient(Gradient(colors: [dark.opacity(deep), .clear]), center: middle, startRadius: 0, endRadius: wide * far))
        }
        // Folded twice. One side of a fold catches the light and the other does not.
        let folds: [(from: CGPoint, to: CGPoint, aside: CGSize)] = [
            (CGPoint(x: 0, y: whole.height * 0.502), CGPoint(x: wide, y: whole.height * 0.498), CGSize(width: 0, height: wide * 0.022)),
            (CGPoint(x: wide * 0.497, y: 0), CGPoint(x: wide * 0.502, y: whole.height), CGSize(width: wide * 0.022, height: 0)),
        ]
        for fold in folds {
            for (side, colour) in [(-1.0, dark.opacity(0.13)), (1, Color.white.opacity(0.22))] {
                let out = CGPoint(x: fold.from.x + fold.aside.width * side, y: fold.from.y + fold.aside.height * side)
                var band = Path()
                band.addLines([
                    fold.from, fold.to, CGPoint(x: fold.to.x + fold.aside.width * side, y: fold.to.y + fold.aside.height * side), out,
                ])
                band.closeSubpath()
                context.fill(band, with: .linearGradient(Gradient(colors: [colour, .clear]), startPoint: fold.from, endPoint: out))
            }
            var crease = Path()
            crease.addLines([fold.from, fold.to])
            context.stroke(crease, with: .color(dark.opacity(0.28)), lineWidth: wide * 0.0016)
        }
    }

    private static func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
    /// 0 to 1, and the same every time.
    private static func chance(_ number: Int) -> Double { abs(sin(Double(number) * 12.9898 + 4.1) * 43758.5453).truncatingRemainder(dividingBy: 1) }
}

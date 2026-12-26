import SwiftUI

/// The plan on its sheet, to press on: what nobody has seen is dashed and asks what it is, a door or a window in an outer wall
/// can get a balcony, a room can get its name, and a balcony is pulled by its edge. It takes the place of `HomeDrawing` in
/// `PlanSheet`, and has its questions with it.
struct SheetDrawing: View {
    @Binding var steps: SheetSteps
    /// As in `HomeDrawing`.
    var turn = Angle.degrees(45)
    var lying = 1.0
    /// Whether anything can be changed. Not when the scan has been sent.
    var isOpen = true
    /// The floor lies on the ground, so what is outside it may be a terrace.
    var isOnTheGround = true

    @State private var page: SheetOnPage
    @State private var asked: SheetTarget?
    @State private var pull: Pull?
    /// The paper is not moved while a finger holds an edge.
    @State private var held: Frame?
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private struct Pull: Equatable {
        var index: Int
        var side: Int
        /// As it will be, in the scan's own measures and on the page.
        var there: Outdoors
        var shown: SheetOnPage.Outside
    }

    init(steps: Binding<SheetSteps>, turn: Angle = .degrees(45), lying: Double = 1, isOpen: Bool = true, isOnTheGround: Bool = true, asked: SheetTarget? = nil) {
        (_steps, self.turn) = (steps, turn)
        (self.lying, self.isOpen, self.isOnTheGround) = (lying, isOpen && ScanParts.glass, isOnTheGround)
        _page = State(initialValue: SheetOnPage(steps.wrappedValue.now))
        _asked = State(initialValue: asked)
    }

    /// The part of the plan that is seen, in metres.
    nonisolated struct Frame: Equatable {
        var low: PlanPoint
        var high: PlanPoint
    }

    var body: some View {
        GeometryReader { paper in
            let frame = held ?? frame(in: paper.size)
            Laid(page: page, frame: frame, turn: turn, lying: lying, asked: isOpen ? asked : nil, pull: pull.map { ($0.index, $0.side, $0.shown) })
                .animation(reducesMotion ? nil : .spring(duration: 0.42, bounce: 0.05), value: frame)
                // The balcony fills the sheet while one is at it, and the rest of the home must not lie outside the paper.
                .mask { Rectangle().padding(isNear ? -Self.margin : -80).blur(radius: isNear ? 6 : 0) }
                .contentShape(Rectangle().inset(by: -Self.margin))
                .gesture(isOpen && lying == 1 ? press(paper.size) : nil)
                .highPriorityGesture(isOpen && isNear ? pulling(paper.size) : nil)
        }
        .onChange(of: steps.now) { page = SheetOnPage(steps.now) }
        .onChange(of: isOpen) { if !isOpen { asked = nil } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
        .accessibilityActions { if isOpen { actions } }
        .sensoryFeedback(.selection, trigger: pull.map { ($0.there.reach(of: $0.side) * 10).rounded() })
        .modifier(SheetQuestions(steps: $steps, asked: $asked, isOnTheGround: isOnTheGround))
        .preference(key: SheetIsHeld.self, value: isNear)
    }

    /// Points round the plan that also belong to it. The paper has more.
    private static let margin = 14.0
    /// Half a finger.
    private static let finger = 24.0

    private var isNear: Bool { if case .outdoors = asked { true } else { false } }

    private func frame(in size: CGSize) -> Frame {
        guard case .outdoors(let index) = asked, page.outdoors.indices.contains(index) else { return Frame(low: page.home.low, high: page.home.high) }
        let outline = page.outdoors[index].there.outline
        // Room for the measures round it, and to pull it out.
        let room = PlanPoint(x: 1.5, y: 1.5)
        let low = PlanPoint(x: outline.map(\.x).min()!, y: outline.map(\.y).min()!) - room
        let high = PlanPoint(x: outline.map(\.x).max()!, y: outline.map(\.y).max()!) + room
        return Frame(low: low, high: high)
    }

    private func press(_ size: CGSize) -> some Gesture {
        SpatialTapGesture().onEnded { tap in
            let frame = frame(in: size), placed = SheetOnPage.Placed(low: frame.low, high: frame.high, wide: size.width, tall: size.height)
            asked = page.target(at: placed.inHome(PlanPoint(x: tap.location.x, y: tap.location.y)), within: Self.finger / placed.scale)
        }
    }

    private func pulling(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { drag in
                guard case .outdoors(let index) = asked, page.outdoors.indices.contains(index) else { return }
                let frame = held ?? frame(in: size), placed = SheetOnPage.Placed(low: frame.low, high: frame.high, wide: size.width, tall: size.height)
                let start = placed.inHome(PlanPoint(x: drag.startLocation.x, y: drag.startLocation.y))
                guard let side = pull?.side ?? page.outdoors[index].side(near: start, within: Self.finger * 1.6 / placed.scale) else { return }
                held = frame
                let there = page.outdoors[index].there
                let far = PlanPoint(x: drag.translation.width, y: drag.translation.height).dot(there.out(from: side)) / placed.scale
                let next = steps.now.pulling(index, side: side, by: far)
                if next != pull?.there { pull = Pull(index: index, side: side, there: next, shown: page.pulled(index, side: side, to: next, in: steps.now)) }
            }
            .onEnded { _ in
                if let pull { steps.take(steps.now.changing(pull.index, to: pull.there)) }
                // The page before the hand is let go of, for the edge not to spring back first.
                page = SheetOnPage(steps.now)
                (pull, held) = (nil, nil)
            }
    }

    // MARK: For whoever cannot see it

    private var words: String {
        let outside = steps.now.outdoors.map(\.name)
        return (["Planritning"] + [steps.now.question].compactMap(\.self) + outside).joined(separator: ". ")
    }

    @ViewBuilder private var actions: some View {
        ForEach(page.unseen + page.answered, id: \.wall) { gap in
            Button("Väggen som inte syntes, \(Metres.words((gap.to - gap.from).length))") { asked = .unseen(gap.wall) }
        }
        ForEach(page.ways, id: \.target) { way in
            Button("\(SheetQuestions.name(of: way.target)) ut, \(Metres.words((way.to - way.from).length))") { asked = way.target }
        }
        ForEach(steps.now.scan.rooms.indices, id: \.self) { index in Button(steps.now.scan.rooms[index].name) { asked = .room(index) } }
        ForEach(steps.now.outdoors.indices, id: \.self) { index in Button(steps.now.outdoors[index].name) { asked = .outdoors(index) } }
    }
}

/// The same sheet where it is only looked at: in the list, on the plan's own page, and in the file one shares.
struct SheetPicture: View {
    let page: SheetOnPage
    var turn = Angle.degrees(45)
    var lying = 1.0

    var body: some View {
        // Most homes have nothing outside, and then there is nothing to lay under or over the home.
        if page.outdoors.isEmpty, page.unseen.isEmpty, page.floors.isEmpty {
            HomeDrawing(home: page.home, turn: turn, lying: lying)
        } else {
            Laid(page: page, frame: .init(low: page.home.low, high: page.home.high), turn: turn, lying: lying, asked: nil, pull: nil)
                .accessibilityHidden(true)
        }
    }
}

nonisolated enum Metres {
    /// "3,2 m". The number and its unit are never on two lines.
    static func words(_ length: Double) -> String {
        length.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "sv_SE"))) + "\u{a0}m"
    }
}

/// The three layers: what lies outside under the home's own walls, the home, and what is asked about over them.
private struct Laid: View, Animatable {
    let page: SheetOnPage
    var frame: SheetDrawing.Frame
    let turn: Angle
    var lying: Double
    let asked: SheetTarget?
    let pull: (index: Int, side: Int, shown: SheetOnPage.Outside)?

    typealias Point = AnimatablePair<Double, Double>
    nonisolated var animatableData: AnimatablePair<Double, AnimatablePair<Point, Point>> {
        get { .init(lying, .init(.init(frame.low.x, frame.low.y), .init(frame.high.x, frame.high.y))) }
        set {
            lying = newValue.first
            frame.low = PlanPoint(x: newValue.second.first.first, y: newValue.second.first.second)
            frame.high = PlanPoint(x: newValue.second.second.first, y: newValue.second.second.second)
        }
    }

    private var home: HomeModel {
        var home = page.home
        (home.low, home.high) = (frame.low, frame.high)
        return home
    }

    /// It comes when the home has lain down, as the names do.
    private var shown: Double { min(max((lying - 0.8) / 0.2, 0), 1) }
    private var outside: [SheetOnPage.Outside] {
        var outside = page.outdoors
        if let pull, outside.indices.contains(pull.index) { outside[pull.index] = pull.shown }
        return outside
    }

    var body: some View {
        ZStack {
            canvas { context, placed in
                for floor in page.floors {
                    context.fill(Path { path in
                        path.addLines(floor.map(placed.at))
                        path.closeSubpath()
                    }, with: .color(.white))
                }
                OutdoorsInk.draw(outside, context, placed)
            }
            HomeDrawing(home: home, turn: turn, lying: lying)
            canvas { context, placed in
                for gap in page.unseen { dash(gap, isAsked: asked == .unseen(gap.wall), context, placed) }
                if let way = page.ways.first(where: { $0.target == asked }) { ring(way.from, way.to, context, placed) }
                if let gap = page.answered.first(where: { .unseen($0.wall) == asked }) { ring(gap.from, gap.to, context, placed) }
                if case .outdoors(let index) = asked, outside.indices.contains(index) { handles(outside[index], context, placed) }
            }
        }
        .allowsHitTesting(false)
    }

    /// As large as `HomeDrawing` draws, for nothing to be cut off that it does not cut off.
    private func canvas(_ draw: @escaping (GraphicsContext, SheetOnPage.Placed) -> Void) -> some View {
        let bleed = 80.0
        return Canvas { context, size in
            var context = context
            context.translateBy(x: bleed, y: bleed)
            draw(context, SheetOnPage.Placed(low: frame.low, high: frame.high, wide: size.width - 2 * bleed, tall: size.height - 2 * bleed))
        }
        .padding(-bleed)
        .opacity(shown)
    }

    private func path(_ from: PlanPoint, _ to: PlanPoint, _ placed: SheetOnPage.Placed) -> Path {
        Path { path in
            path.move(to: placed.at(from))
            path.addLine(to: placed.at(to))
        }
    }

    private func dash(_ gap: (wall: Int, from: PlanPoint, to: PlanPoint), isAsked: Bool, _ context: GraphicsContext, _ placed: SheetOnPage.Placed) {
        let line = path(gap.from, gap.to, placed), thick = max(HomeModel.usualThickness * placed.scale, 3.5)
        if isAsked { context.stroke(line, with: .color(.ritbySignal.opacity(0.75)), style: StrokeStyle(lineWidth: thick + 11, lineCap: .round)) }
        context.stroke(line, with: .color(.ritbySignalOnPaper), style: StrokeStyle(lineWidth: thick, dash: [thick * 1.7, thick * 1.1]))
    }

    private func ring(_ from: PlanPoint, _ to: PlanPoint, _ context: GraphicsContext, _ placed: SheetOnPage.Placed) {
        var context = context
        context.blendMode = .multiply
        context.stroke(path(from, to, placed), with: .color(.ritbySignal.opacity(0.75)), style: StrokeStyle(lineWidth: 18, lineCap: .round))
    }

    /// Something to take hold of on every side that can be pulled, and how long the sides are.
    private func handles(_ outside: SheetOnPage.Outside, _ context: GraphicsContext, _ placed: SheetOnPage.Placed) {
        let there = outside.there
        for side in outside.loose {
            let (from, to) = there.side(side), out = there.out(from: side)
            let isPulled = pull?.side == side
            context.stroke(path(from, to, placed), with: .color(.ritbyBronze), lineWidth: isPulled ? 3 : 2)
            let middle = placed.at((from + to) * 0.5)
            let size = isPulled ? 26.0 : 22.0
            let knob = Path(ellipseIn: CGRect(x: middle.x - size / 2, y: middle.y - size / 2, width: size, height: size))
            context.fill(knob, with: .color(.ritbyBronze))
            context.stroke(knob, with: .color(.white), lineWidth: 2)
            // Two small arrows, the ways it can go.
            for way in [out, out * -1] {
                let tip = CGPoint(x: middle.x + way.x * 7, y: middle.y + way.y * 7), aside = way.aside
                var arrow = Path()
                arrow.move(to: CGPoint(x: tip.x - way.x * 3.5 + aside.x * 3.5, y: tip.y - way.y * 3.5 + aside.y * 3.5))
                arrow.addLine(to: tip)
                arrow.addLine(to: CGPoint(x: tip.x - way.x * 3.5 - aside.x * 3.5, y: tip.y - way.y * 3.5 - aside.y * 3.5))
                context.stroke(arrow, with: .color(.white), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            }
        }
        measures(outside, context, placed)
    }

    /// One for each way it goes. The two ends of a balcony are as long as each other, and one of them is enough.
    private func measures(_ outside: SheetOnPage.Outside, _ context: GraphicsContext, _ placed: SheetOnPage.Placed) {
        let there = outside.there
        var said: [(way: PlanPoint, length: Double)] = []
        for side in outside.loose {
            let (from, to) = there.side(side), length = (to - from).length, way = (to - from).unit
            guard !said.contains(where: { abs($0.way.cross(way)) < 0.2 && abs($0.length - length) < 0.05 }) else { continue }
            said.append((way, length))
            // The one that is being changed by the finger is the one that is read.
            let isChanged = pull.map { abs(there.out(from: $0.side).cross(way)) < 0.2 } ?? false
            let words = context.resolve(Text(Metres.words(length)).font(.system(size: isChanged ? 19 : 14, weight: .semibold)).monospacedDigit().foregroundStyle(Color.ritbyPlanInk))
            let size = words.measure(in: CGSize(width: 200, height: 40)), out = there.out(from: side)
            let middle = placed.at((from + to) * 0.5)
            let away = 18 + (abs(out.x) * size.width + abs(out.y) * size.height) / 2
            context.draw(words, at: CGPoint(x: middle.x + out.x * away, y: middle.y + out.y * away))
        }
    }
}

/// What lies outside the home, as the finished sheets have it: a thin line, two of them where it is glazed, and its name.
nonisolated enum OutdoorsInk {
    static func draw(_ outside: [SheetOnPage.Outside], _ context: GraphicsContext, _ placed: SheetOnPage.Placed, hasNames: Bool = true) {
        for outside in outside {
            let there = outside.there
            let floor = Path { path in
                path.addLines(there.outline.map(placed.at))
                path.closeSubpath()
            }
            context.fill(floor, with: .color(.white.opacity(0.5)))
            let ink = Color.ritbyPlanInk.opacity(0.7)
            context.stroke(line(outside.edges, placed), with: .color(ink), style: StrokeStyle(lineWidth: 0.9, lineCap: .square))
            if there.isGlazed {
                // The other line runs inside the first, and is cut where the home begins.
                var context = context
                context.clip(to: floor)
                let gap = max(0.12 * placed.scale, 2.6)
                context.stroke(line(outside.edges, placed), with: .color(ink), style: StrokeStyle(lineWidth: gap * 2, lineCap: .square))
                context.stroke(line(outside.edges, placed), with: .color(.white), style: StrokeStyle(lineWidth: gap * 2 - 1.7, lineCap: .square))
                context.stroke(line(outside.edges, placed), with: .color(ink), style: StrokeStyle(lineWidth: 1.8, lineCap: .square))
            }
            guard hasNames else { continue }
            let across = there.outline.map { placed.at($0).x }, room = across.max()! - across.min()! - 10
            func name(_ words: String, _ size: Double) -> GraphicsContext.ResolvedText {
                context.resolve(Text(words).font(.system(size: size, weight: .semibold)).tracking(0.5).foregroundStyle(Color.ritbyPlanInk))
            }
            func wide(_ words: String) -> Double { name(words, 7.5).measure(in: CGSize(width: 1000, height: 100)).width }
            // On two rows where it is narrow, and smaller only when that does not help.
            let whole = there.name.uppercased(), rows = wide(whole) * 0.85 > room ? whole.split(separator: " ").map(String.init) : [whole]
            let size = 7.5 * min(1, max(0.6, room / (rows.map(wide).max() ?? 1))), middle = placed.at(outside.name)
            for (row, words) in rows.enumerated() {
                context.draw(name(words, size), at: CGPoint(x: middle.x, y: middle.y + (Double(row) - Double(rows.count - 1) / 2) * size * 1.35))
            }
        }
    }

    private static func line(_ edges: [SheetOnPage.Edge], _ placed: SheetOnPage.Placed) -> Path {
        Path { path in
            for edge in edges {
                path.move(to: placed.at(edge.from))
                path.addLine(to: placed.at(edge.to))
            }
        }
    }
}

nonisolated extension SheetOnPage.Placed {
    func at(_ point: PlanPoint) -> CGPoint {
        let place = onPaper(point)
        return CGPoint(x: place.x, y: place.y)
    }
}

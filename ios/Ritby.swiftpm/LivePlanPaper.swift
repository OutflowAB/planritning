import SwiftUI

extension Color {
    /// The sheet that a plan lies on, and what it is drawn with. The same as in `PlanSheet` and `HomeDrawing`.
    nonisolated static let ritbyPlanPaper = Color(red: 0.949, green: 0.945, blue: 0.929)
    nonisolated static let ritbyPlanInk = Color(red: 0.078, green: 0.129, blue: 0.11)
    /// `ritbySignal` where it lies on white paper, deep enough to be seen from an arm's length.
    nonisolated static let ritbySignalOnPaper = Color(red: 0.875, green: 0.502, blue: 0.094)
}

/// The home as it looks so far, on a small paper that lies on the camera's picture. One press makes it half the page, one more makes
/// it small again. It lays itself out: put it over the camera, as large as the page.
struct LivePlanPaper: View {
    let feed: LivePlanFeed
    /// Pressed "Klar". The last plan stays while RoomPlan works on the scan.
    let isOver: Bool
    /// Points from the lower edge, for the button under it.
    var above = 102.0
    @State private var isLarge = false

    var body: some View {
        LivePaper(ink: feed.ink, walker: feed.walker, isLarge: $isLarge, above: above)
            .opacity(feed.ink == nil ? 0 : 1)
            .animation(.easeOut(duration: 0.3), value: feed.ink == nil)
            .onChange(of: isOver) { if isOver { feed.end() } }
            .onDisappear(perform: feed.end)
    }
}

struct LivePaper: View {
    let ink: LiveInk?
    let walker: LivePlanFeed.Walker?
    @Binding var isLarge: Bool
    var above = 102.0
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        GeometryReader { page in
            Button(action: turn) {
                paper
                    .frame(width: isLarge ? page.size.width - 32 : 118, height: isLarge ? page.size.height / 2 : 146)
            }
            .buttonStyle(Lying())
            .accessibilityLabel("Planen så här långt")
            .accessibilityValue(ink?.plan.missing.isEmpty ?? true ? "" : "\(ink!.plan.missing.count) ställen utan vägg")
            .accessibilityHint(isLarge ? "Gör den liten" : "Gör den stor")
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(EdgeInsets(top: 0, leading: 16, bottom: above, trailing: 16))
        }
    }

    private var paper: some View {
        VStack(spacing: 0) {
            ZStack {
                if let ink {
                    LiveDrawing(ink: ink, frame: ink.plan.frame)
                        .animation(reducesMotion ? nil : .easeInOut(duration: 0.6), value: ink.plan.frame)
                    if let walker {
                        WalkerMark(walker: walker, frame: ink.plan.frame, isLarge: isLarge)
                            .animation(.linear(duration: LivePlanFeed.pause), value: walker)
                            .animation(reducesMotion ? nil : .easeInOut(duration: 0.6), value: ink.plan.frame)
                    }
                }
            }
            .padding(isLarge ? 18 : 9)
            if isLarge, let words = ink?.plan.words {
                Text(words)
                    .font(.footnote)
                    .foregroundStyle(Color.ritbyPlanInk.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(EdgeInsets(top: 0, leading: 20, bottom: 16, trailing: 20))
                    // When there is a paper to stand on, and gone before it is not there.
                    .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.22)), removal: .opacity.animation(.easeOut(duration: 0.05))))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .overlay(alignment: .topTrailing) {
            Image(systemName: isLarge ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                .contentTransition(.identity)
                .font(.system(size: 14, weight: .semibold))
                .scaleEffect(isLarge ? 1 : 0.65, anchor: .topTrailing)
                .foregroundStyle(Color.ritbyPlanInk.opacity(0.4))
                .padding(isLarge ? 14 : 7)
        }
        .background { RoundedRectangle(cornerRadius: isLarge ? 6 : 4).fill(Color.ritbyPlanPaper).shadow(color: .black.opacity(0.35), radius: 10, y: 5) }
        .contentShape(Rectangle())
        .geometryGroup()
    }

    private func turn() {
        // Whoever makes it small again wants to go on scanning.
        withAnimation(reducesMotion ? nil : isLarge ? .easeOut(duration: 0.18) : .spring(duration: 0.36, bounce: 0.12)) { isLarge.toggle() }
    }

    private struct Lying: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.scaleEffect(configuration.isPressed ? 0.98 : 1).animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

/// The plan as lines that only have to be put down. They are made where the plan is made, off the main thread, in metres and as the
/// scan lies: to move the paper is then to move them all at once.
nonisolated struct LiveInk: Equatable, Sendable {
    let plan: LivePlan
    fileprivate let floor, walls, begun, windows, openings, leaves, swings, missing: Path

    static func == (one: LiveInk, other: LiveInk) -> Bool { one.plan == other.plan }

    init(_ plan: LivePlan) {
        func point(_ point: PlanPoint) -> CGPoint { CGPoint(x: point.x, y: point.y) }
        func lines(_ lines: [LivePlan.Line]) -> Path {
            Path { path in
                for line in lines {
                    path.move(to: point(line.from))
                    path.addLine(to: point(line.to))
                }
            }
        }
        self.plan = plan
        floor = Path { path in
            for floor in plan.floors {
                path.addLines(floor.map(point))
                path.closeSubpath()
            }
        }
        (walls, begun, windows, missing) = (lines(plan.walls), lines(plan.begun), lines(plan.windows), lines(plan.missing))
        openings = lines(plan.openings + plan.doors.map { .init(from: $0.hinge, to: $0.closed) })
        leaves = lines(plan.doors.map { .init(from: $0.hinge, to: $0.open) })
        swings = Path { path in
            for door in plan.doors {
                let (closed, open) = (door.closed - door.hinge, door.open - door.hinge)
                path.move(to: point(door.closed))
                // A quarter of a circle, near enough for a line half a point wide.
                path.addCurve(
                    to: point(door.open), control1: point(door.hinge + closed + open * 0.5523), control2: point(door.hinge + open + closed * 0.5523)
                )
            }
        }
    }
}

/// The way from the scan to the paper, for the drawing and for the mark on it.
private nonisolated struct Laid {
    let frame: LivePlan.Frame
    let size: CGSize
    var scale: Double { min(size.width / frame.size.x, size.height / frame.size.y) }
    var transform: CGAffineTransform {
        CGAffineTransform(translationX: size.width / 2, y: size.height / 2)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -frame.middle.x, y: -frame.middle.y)
            .rotated(by: frame.turn)
    }
}

extension LivePlan.Frame: nonisolated Animatable {
    typealias Numbers = AnimatablePair<Double, AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>>>
    nonisolated var animatableData: Numbers {
        get { .init(turn, .init(.init(middle.x, middle.y), .init(size.x, size.y))) }
        set {
            turn = newValue.first
            middle = PlanPoint(x: newValue.second.first.first, y: newValue.second.first.second)
            size = PlanPoint(x: newValue.second.second.first, y: newValue.second.second.second)
        }
    }
}

struct LiveDrawing: View, Animatable {
    let ink: LiveInk
    var frame: LivePlan.Frame

    nonisolated var animatableData: LivePlan.Frame.Numbers {
        get { frame.animatableData }
        set { frame.animatableData = newValue }
    }

    var body: some View {
        // Not on a thread of its own: then the mark would be where one stands before the plan had come there.
        Canvas { [ink, frame] context, size in Self.draw(ink, frame, context, size) }
            .accessibilityHidden(true)
    }

    nonisolated static func draw(_ ink: LiveInk, _ frame: LivePlan.Frame, _ context: GraphicsContext, _ size: CGSize) {
        let laid = Laid(frame: frame, size: size), transform = laid.transform
        let thick = max(HomeModel.usualThickness * laid.scale, 2.4), thin = max(thick * 0.3, 1)
        func stroke(_ path: Path, _ colour: Color, _ width: Double, _ cap: CGLineCap = .butt, dash: [CGFloat] = []) {
            guard !path.isEmpty else { return }
            context.stroke(path.applying(transform), with: .color(colour), style: StrokeStyle(lineWidth: width, lineCap: cap, lineJoin: .miter, dash: dash))
        }
        context.fill(ink.floor.applying(transform), with: .color(.white))
        stroke(ink.missing, .ritbySignalOnPaper, max(thick * 0.75, 2.2), dash: [max(thick * 1.3, 4.5), max(thick * 0.8, 2.8)])
        stroke(ink.begun, .ritbyPlanInk.opacity(0.5), thin)
        // Square ends close the corners.
        stroke(ink.walls, .ritbyPlanInk, thick, .square)
        stroke(ink.openings, .white, thick + 0.8)
        stroke(ink.windows, .ritbyPlanInk, thick)
        stroke(ink.windows, .white, thick - 1.4)
        stroke(ink.swings, .ritbyPlanInk.opacity(0.4), 0.6)
        stroke(ink.leaves, .ritbyPlanInk.opacity(0.85), min(1.2, thick * 0.35))
    }
}

/// Where one stands, and which way one looks.
private struct WalkerMark: View, Animatable {
    var walker: LivePlanFeed.Walker
    var frame: LivePlan.Frame
    let isLarge: Bool

    nonisolated var animatableData: AnimatablePair<LivePlan.Frame.Numbers, AnimatablePair<Double, AnimatablePair<Double, Double>>> {
        get { .init(frame.animatableData, .init(walker.way, .init(walker.place.x, walker.place.y))) }
        set {
            frame.animatableData = newValue.first
            walker = .init(place: PlanPoint(x: newValue.second.second.first, y: newValue.second.second.second), way: newValue.second.first)
        }
    }

    var body: some View {
        GeometryReader { paper in
            let place = CGPoint(x: walker.place.x, y: walker.place.y).applying(Laid(frame: frame, size: paper.size).transform)
            let size = isLarge ? 15.0 : 9.0
            ZStack {
                // What the camera sees, about.
                Path { path in
                    path.move(to: CGPoint(x: size * 2, y: size * 2))
                    path.addArc(center: CGPoint(x: size * 2, y: size * 2), radius: size * 2, startAngle: .degrees(-32), endAngle: .degrees(32), clockwise: false)
                    path.closeSubpath()
                }
                .fill(RadialGradient(colors: [Color.ritbyBronze.opacity(0.5), Color.ritbyBronze.opacity(0)], center: .center, startRadius: size * 0.4, endRadius: size * 2))
                .frame(width: size * 4, height: size * 4)
                .rotationEffect(.radians(walker.way + frame.turn))
                Circle()
                    .fill(Color.ritbyBronze)
                    .stroke(.white, lineWidth: isLarge ? 2.5 : 1.8)
                    .frame(width: size, height: size)
            }
            .position(place)
        }
        .accessibilityHidden(true)
    }
}

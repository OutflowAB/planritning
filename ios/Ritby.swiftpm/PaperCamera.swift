import SwiftUI

/// The camera over an old drawing. Three lines say what makes a good picture and answer by themselves as one aims; the paper gets
/// an edge of light when the phone has found it. Pictures and files that there are already lie one press away.
struct PaperCamera: View {
    /// "En trappa upp", when there is a floor before this one.
    var title: String? = nil
    /// The picture, how the phone was held (see `PaperLens`), and where it lay on the screen.
    let onTook: (UIImage, Int, CGRect) -> Void
    let onPhotos: () -> Void
    let onFiles: () -> Void

    private enum Way { case starts, isOpen, isOff, isMissing }

    @State private var way = Way.starts
    @State private var presses = 0
    @State private var seen = PaperGlance()
    /// What was seen the time before. A line changes when two in a row say the same, or it would flicker.
    @State private var before = PaperGlance()
    @State private var isTaking = false
    /// The camera gave no picture.
    @State private var isLost = false
    @State private var frame = CGRect.zero
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            picture
                .aspectRatio(3 / 4, contentMode: .fit)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            lines
                .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
                .opacity(way == .isOpen ? 1 : 0)
            HStack {
                aside("Bilder", "photo.on.rectangle", onPhotos)
                shutter
                aside("Filer", "folder", onFiles)
            }
            .padding(EdgeInsets(top: 0, leading: 26, bottom: 14, trailing: 26))
        }
        .navigationTitle(title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(Feel.starts, trigger: presses)
        .alert("Kameran gav ingen bild. Försök igen, eller välj en bild som ni redan har.", isPresented: $isLost) { Button("OK") {} }
        .task { await open() }
        // The phone's settings may have been visited meanwhile.
        .onChange(of: scenePhase) { if scenePhase == .active, way == .isOff { Task { await open() } } }
    }

    private func open() async {
        guard PaperLens.exists else { return way = .isMissing }
        way = await Camera.isAllowed() ? .isOpen : .isOff
    }

    private var picture: some View {
        ZStack {
            Color.black.opacity(0.35)
            switch way {
            case .starts: EmptyView()
            case .isOpen:
                PaperLens(presses: presses, onSees: see, onTook: took)
                    .overlay { edge }
                    .accessibilityElement()
                    .accessibilityLabel("Kameran")
                    .accessibilityAddTraits(.updatesFrequently)
                    .accessibilityValue(seen.corners == nil ? "Letar efter ritningen" : "Ritningen är med")
            case .isOff:
                VStack(spacing: 8) {
                    Text("Kameran är avstängd för Ritby. Slå på den i Inställningar, eller välj en bild som ni redan har.")
                        .foregroundStyle(Color.ritbyInk)
                        .multilineTextAlignment(.center)
                    Button("Öppna Inställningar") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                        .buttonStyle(.ritbyWords)
                }
                .padding(26)
            case .isMissing:
                Text("Välj en bild eller en fil med ritningen.")
                    .foregroundStyle(Color.ritbyInk)
                    .multilineTextAlignment(.center)
                    .padding(26)
            }
        }
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
    }

    /// Round the paper that the phone has found.
    private var edge: some View {
        GeometryReader { place in
            if let corners = seen.corners {
                let isGood = seen.isWhole && seen.isStraight && seen.isLight
                PaperEdge(corners: corners.all.map { CGPoint(x: $0.x * place.size.width, y: $0.y * place.size.height) })
                    .stroke(Color.ritbySignal.opacity(isGood ? 1 : 0.55), style: StrokeStyle(lineWidth: isGood ? 3 : 2, lineJoin: .round))
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
    }

    private var lines: some View {
        let isLarge = textSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        return layout {
            line("Hela ritningen", "viewfinder", seen.isWhole, isLarge)
            line("Rakt uppifrån", "arrow.down.to.line", seen.isStraight, isLarge)
            line("Bra ljus", "sun.max", seen.isLight, isLarge)
        }
    }

    private func line(_ words: String, _ sign: String, _ isMet: Bool, _ isLarge: Bool) -> some View {
        let layout = isLarge ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 6))
        return layout {
            Image(systemName: isMet ? "checkmark" : sign)
                .font(.system(size: 18, weight: isMet ? .semibold : .regular))
                .contentTransition(reducesMotion ? .opacity : .symbolEffect(.replace))
                .frame(width: 26, height: 22)
                .foregroundStyle(isMet ? Color.ritbySignal : Color.ritbySoft)
            Text(words)
                .font(.subheadline)
                .foregroundStyle(isMet ? Color.ritbyInk : Color.ritbySoft)
                .lineLimit(isLarge ? 2 : 1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: isLarge ? .leading : .center)
        .animation(Motion.says, value: isMet)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isMet ? "Ja" : "Inte än")
    }

    private var shutter: some View {
        Button {
            isTaking = true
            presses += 1
        } label: {
            Circle()
                .fill(Color.ritbyBronze)
                .padding(6)
                .overlay { Circle().strokeBorder(Color.ritbyInk, lineWidth: 3) }
                .frame(width: 76, height: 76)
        }
        .buttonStyle(Shutter())
        .disabled(way != .isOpen || isTaking)
        .opacity(way == .isOff || way == .isMissing ? 0 : 1)
        .accessibilityLabel("Ta bilden")
    }

    private struct Shutter: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.93 : 1)
                .animation(.spring(duration: 0.22), value: configuration.isPressed)
        }
    }

    private func aside(_ words: String, _ sign: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: sign).font(.system(size: 21)).frame(height: 24)
                Text(words).font(.subheadline)
            }
            .foregroundStyle(Color.ritbyInk)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isTaking)
        .accessibilityElement(children: .combine)
    }

    private func see(_ now: PaperGlance) {
        guard !isTaking else { return }
        var next = seen
        if (now.corners == nil) == (before.corners == nil) { next.corners = now.corners }
        if now.isWhole == before.isWhole { next.isWhole = now.isWhole }
        if now.isStraight == before.isStraight { next.isStraight = now.isStraight }
        if now.isLight == before.isLight { next.isLight = now.isLight }
        before = now
        guard next != seen else { return }
        // It glides after the paper instead of jumping between the times that the phone looks.
        withAnimation(reducesMotion ? nil : .linear(duration: 0.16)) { seen = next }
    }

    private func took(_ picture: UIImage?, _ turns: Int) {
        guard let picture else { return (isTaking, isLost) = (false, true) }
        onTook(picture, turns, frame)
    }
}

/// The four sides of a paper, wherever its corners lie.
nonisolated struct PaperEdge: Shape {
    var corners: [CGPoint]
    var animatableData: AnimatablePair<AnimatablePair<CGPoint.AnimatableData, CGPoint.AnimatableData>, AnimatablePair<CGPoint.AnimatableData, CGPoint.AnimatableData>> {
        get { AnimatablePair(AnimatablePair(corners[0].animatableData, corners[1].animatableData), AnimatablePair(corners[2].animatableData, corners[3].animatableData)) }
        set {
            corners[0].animatableData = newValue.first.first
            corners[1].animatableData = newValue.first.second
            corners[2].animatableData = newValue.second.first
            corners[3].animatableData = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines(corners)
        path.closeSubpath()
        return path
    }
}

/// The paper gets up from the camera's picture and lies down straight on the table. This is the picture of it while it does.
struct PaperLifts: ViewModifier, Animatable {
    /// Where its corners were on the screen, from the top left and round.
    let from: [CGPoint]
    let to: CGRect
    /// Where the whole screen begins.
    let origin: CGPoint
    var part: Double
    var animatableData: Double { get { part } set { part = newValue } }

    func body(content: Content) -> some View {
        content
            .frame(width: to.width, height: to.height)
            // It throws its shadow as it leaves the table that it was photographed on.
            .background { PaperFace(wide: to.width).opacity(min(1, part * 2)) }
            .projectionEffect(Self.projection(of: to.size, on: Self.corners(from: from, to: to, part: part).map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) }))
    }

    /// The corners go round the middle of the paper on their way, for one that was photographed from the side turns upright as well.
    static func corners(from: [CGPoint], to: CGRect, part: Double) -> [CGPoint] {
        let ends = [CGPoint(x: to.minX, y: to.minY), CGPoint(x: to.maxX, y: to.minY), CGPoint(x: to.maxX, y: to.maxY), CGPoint(x: to.minX, y: to.maxY)]
        let start = CGPoint(x: from.map(\.x).reduce(0, +) / 4, y: from.map(\.y).reduce(0, +) / 4)
        let middle = CGPoint(x: start.x + (to.midX - start.x) * part, y: start.y + (to.midY - start.y) * part)
        var first: Double?
        return zip(from, ends).map { one, end in
            let angle = atan2(one.y - start.y, one.x - start.x)
            var turn = atan2(end.y - to.midY, end.x - to.midX) - angle
            // All four go the same way round, and that is the shorter one.
            turn -= ((turn - (first ?? 0)) / (2 * .pi)).rounded() * 2 * .pi
            first = first ?? turn
            let far = hypot(one.x - start.x, one.y - start.y), out = far + (hypot(end.x - to.midX, end.y - to.midY) - far) * part
            return CGPoint(x: middle.x + cos(angle + turn * part) * out, y: middle.y + sin(angle + turn * part) * out)
        }
    }

    /// What lays a flat picture so that its corners are where these are (Heckbert, "Fundamentals of Texture Mapping", 1989).
    static func projection(of size: CGSize, on corner: [CGPoint]) -> ProjectionTransform {
        let across = CGPoint(x: corner[1].x - corner[2].x, y: corner[1].y - corner[2].y), down = CGPoint(x: corner[3].x - corner[2].x, y: corner[3].y - corner[2].y)
        let left = CGPoint(x: corner[0].x - corner[1].x + corner[2].x - corner[3].x, y: corner[0].y - corner[1].y + corner[2].y - corner[3].y)
        let whole = across.x * down.y - down.x * across.y
        var flat = ProjectionTransform()
        guard abs(whole) > 0.001, size.width > 0, size.height > 0 else { return flat }
        let (g, h) = ((left.x * down.y - down.x * left.y) / whole, (across.x * left.y - left.x * across.y) / whole)
        flat.m11 = (corner[1].x - corner[0].x + g * corner[1].x) / size.width
        flat.m12 = (corner[1].y - corner[0].y + g * corner[1].y) / size.width
        flat.m13 = g / size.width
        flat.m21 = (corner[3].x - corner[0].x + h * corner[3].x) / size.height
        flat.m22 = (corner[3].y - corner[0].y + h * corner[3].y) / size.height
        flat.m23 = h / size.height
        (flat.m31, flat.m32, flat.m33) = (corner[0].x, corner[0].y, 1)
        return flat
    }
}

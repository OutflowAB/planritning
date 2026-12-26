import SwiftUI

// The few movements that Ritby has, and what each of them feels like in the hand. They stand in one place so that they stay few:
// a home lies down and is a plan (PlanSheet), a plan grows out of its place in the list and goes back there, a saved one flies
// to its place, and an old drawing becomes a new one. None of them holds up a press, and with Reduce Motion none of them is made.

enum Motion {
    /// Something grows to fill the page.
    static let opens = Animation.spring(duration: 0.42, bounce: 0.1)
    /// The way back is always the shorter one.
    static let closes = Animation.spring(duration: 0.28)
    /// What a finger held and let go of.
    static let springsBack = Animation.spring(duration: 0.45, bounce: 0.18)
    /// The home that one has just walked through becomes a plan.
    static let liesDown = Animation.timingCurve(0.5, 0, 0.12, 1, duration: 1.2)
    /// A paper on its way to its place in the list.
    static let lands = Animation.spring(duration: 0.55, bounce: 0.12)
    /// The light that goes down over the old drawing.
    static let becomesNew = Animation.timingCurve(0.45, 0, 0.3, 1, duration: 1.6)
    /// Words that are changed for others.
    static let says = Animation.easeOut(duration: 0.2)
}

enum Feel {
    /// The scan begins.
    static let starts = SensoryFeedback.impact(weight: .medium)
    /// The home lies flat on its paper.
    static let liesFlat = SensoryFeedback.impact(flexibility: .soft, intensity: 0.7)
    /// Saved or approved, and in its place. Also when the new plan is there to be seen.
    static let isInPlace = SensoryFeedback.success
    /// Another floor, or the end of what can be pulled.
    static let passes = SensoryFeedback.selection
    /// The picture of an old drawing is not good enough.
    static let isPoor = SensoryFeedback.warning
}

// MARK: - Paper

extension Color {
    static let ritbyPaper = Color(red: 0.949, green: 0.945, blue: 0.929)
}

/// The sheet itself, for behind what is drawn on it. The shadow is the sheet's own: a shadow round a whole picture is slow to scroll.
struct PaperFace: View {
    /// How wide the paper is on the page. The shadow of a small one is small.
    var wide = 340.0
    @Environment(\.isForPrint) private var isForPrint

    var body: some View {
        RoundedRectangle(cornerRadius: max(1.5, wide * 0.012))
            .fill(isForPrint ? Color.white : .ritbyPaper)
            .shadow(color: .black.opacity(0.5), radius: wide * 0.05, y: wide * 0.053)
    }
}

private struct ForPrintKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// The sheet is drawn for a file, where the paper is white.
    var isForPrint: Bool {
        get { self[ForPrintKey.self] }
        set { self[ForPrintKey.self] = newValue }
    }
}

/// Laid out at one size and then only made larger or smaller, so that a sheet is the same in the list, on its way there and alone.
struct PaperAtAnySize<Content: View>: View {
    private static var wide: Double { 340 }
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { place in
            content
                .frame(width: Self.wide, height: Self.wide / PlanSheet.shape)
                .scaleEffect(place.size.width / Self.wide, anchor: .topLeading)
        }
        .aspectRatio(PlanSheet.shape, contentMode: .fit)
    }
}

/// A plan on its paper, wherever it comes from: the web's picture, and for one that was scanned here the phone's own drawing until
/// that picture has come. The paper is there from the start, so nothing moves when the picture does.
struct PlanPaper: View {
    let library: Library
    let plan: Plan
    var office: String?
    /// The sheet and not the small picture.
    var isLarge = false
    @State private var fetched: UIImage?
    @State private var isWaiting = false

    var body: some View {
        ZStack {
            if let picture {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFit()
                    .clipped(antialiased: true)
                    .background { GeometryReader { PaperFace(wide: $0.size.width) } }
                    .transition(.opacity)
            } else if let own = plan.own {
                PaperAtAnySize { PlanSheet(page: .of(own), address: plan.address ?? "", office: office, comesUp: false) }
            } else if isWaiting, isLarge {
                Text(Outbox.noNetwork).foregroundStyle(.black.opacity(0.5))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            GeometryReader { PaperFace(wide: $0.size.width) }.opacity(picture == nil ? 1 : 0)
        }
        .aspectRatio(picture.map { $0.size.width / $0.size.height } ?? PlanSheet.shape, contentMode: .fit)
        .aspectRatio(PlanSheet.shape, contentMode: .fit)
        .task(id: address) {
            // Asked for again for as long as one looks at it: the network may be on its way back.
            while !address.isEmpty, Self.seen(address) == nil, !Task.isCancelled {
                // Unpacked before it is shown, and not on the way to the screen, where it would be seen as a jerk.
                if let data = await library.picture(address), let found = await UIImage(data: data)?.byPreparingForDisplay() {
                    Self.pictures.setObject(found, forKey: address as NSString, cost: Int(found.size.width * found.scale * found.size.height * found.scale) * 4)
                    withAnimation(Motion.says) { fetched = found }
                } else {
                    withAnimation(Motion.says) { isWaiting = true }
                    try? await Task.sleep(for: .seconds(6))
                }
            }
        }
        // A list keeps every paper that it has shown once. Their pictures it must let go of, or hundreds of plans fill the phone.
        .onDisappear { fetched = nil }
    }

    private var address: String { isLarge ? plan.sheet : plan.thumb }
    /// The small one stands in for the sheet until that has come, so that a plan is never seen to open as an empty paper.
    private var picture: UIImage? { Self.seen(address) ?? fetched ?? Self.seen(plan.thumb) }

    /// Unpacked and ready. The system empties it when the memory is needed, and then they are fetched again.
    private static let pictures = {
        let pictures = NSCache<NSString, UIImage>()
        // About fifty small ones, which is some screens in each direction.
        pictures.totalCostLimit = 120_000_000
        return pictures
    }()
    private static func seen(_ address: String) -> UIImage? { address.isEmpty ? nil : pictures.object(forKey: address as NSString) }
}

/// The other floors of a house, as sheets that show behind the first.
struct PaperPile: View {
    let floors: Int

    var body: some View {
        GeometryReader { place in
            ForEach(Array([(-3.6, -0.035), (3.2, 0.03)].prefix(max(0, floors - 1)).enumerated()), id: \.offset) { _, lie in
                PaperFace(wide: place.size.width)
                    .overlay { RoundedRectangle(cornerRadius: 2).fill(.black.opacity(0.1)) }
                    .rotationEffect(.degrees(lie.0))
                    .offset(x: place.size.width * lie.1)
            }
        }
        .accessibilityHidden(true)
    }
}

extension SheetOnPage {
    private static var made: [String: (sheet: SheetPlan, page: SheetOnPage)] = [:]
    /// Put together once for each scan, and not every time that a page is drawn.
    static func of(_ scan: Outbox.Waiting) -> SheetOnPage {
        if let known = made[scan.file], known.sheet == scan.sheet { return known.page }
        let page = finished(scan.sheet)
        made[scan.file] = (scan.sheet, page)
        return page
    }
}

// MARK: - Out of its place in the list, and back

extension View {
    /// The paper in the list that a page grows out of.
    func isPlace(of id: String, in space: Namespace.ID) -> some View { modifier(Place(id: id, space: space)) }

    /// The whole page that grows out of it. The system's own zoom: it follows the finger back as well.
    func opensFromPlace(of id: String, in space: Namespace.ID) -> some View { modifier(FromPlace(id: id, space: space)) }

    /// The paper on that page. iOS 17 has no zoom, so there the paper itself comes from the list.
    func comesFromPlace(of id: String) -> some View { modifier(ComesFromPlace(id: id)) }
}

/// Opens a page that says `opensFromPlace`.
func openFromPlace(_ open: () -> Void) {
    if #available(iOS 18, *) { return open() }
    var still = Transaction()
    still.disablesAnimations = true
    withTransaction(still, open)
}

private struct Place: ViewModifier {
    let id: String
    let space: Namespace.ID
    static var known: [String: CGRect] = [:]

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.matchedTransitionSource(id: id, in: space)
        } else {
            content.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { Self.known[id] = $0 }
        }
    }
}

private struct FromPlace: ViewModifier {
    let id: String
    let space: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    func body(content: Content) -> some View {
        if #available(iOS 18, *), !reducesMotion { content.navigationTransition(.zoom(sourceID: id, in: space)) } else { content }
    }
}

private struct ComesFromPlace: ViewModifier {
    let id: String
    @State private var isThere = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content
        } else {
            let from = isThere || reducesMotion ? nil : Place.known[id]
            content
                .visualEffect { paper, place in
                    let here = place.frame(in: .global)
                    return paper
                        .scaleEffect(from.map { $0.width / max(here.width, 1) } ?? 1)
                        .offset(x: from.map { $0.midX - here.midX } ?? 0, y: from.map { $0.midY - here.midY } ?? 0)
                }
                .onAppear { withAnimation(Motion.opens) { isThere = true } }
        }
    }
}

// MARK: - To its place in the list

/// A paper that has just been saved or approved, on its way from the page where that was done to its place among the plans.
/// `ContentView` closes the page, shows the plans and lays this over them, so that all one sees is a paper that moves.
@Observable
final class Landing {
    struct Paper {
        enum Face { case plan(SheetOnPage, address: String, office: String?), picture(UIImage) }
        /// The home that it is in the list.
        var id: Home.ID
        var face: Face
        /// Where it lies on the screen when it starts.
        var from: CGRect

        init(id: Home.ID, face: Face, from: CGRect) { (self.id, self.face, self.from) = (id, face, from) }
        /// An old drawing that has been drawn anew. The floors of a house go to the same place.
        init(_ plan: Drawn, picture: UIImage, from: CGRect) {
            self.init(id: FloorGroup(filePath: plan.filePath)?.run ?? "\(plan.id)", face: .picture(picture), from: from)
        }
    }

    fileprivate(set) var paper: Paper?
    /// Where it is going. Told by the list, when the home is there.
    fileprivate(set) var place: CGRect?
    /// How many have come to their places.
    fileprivate(set) var landed = 0

    func send(_ paper: Paper) { (self.paper, place) = (paper, nil) }

    fileprivate func arrive() {
        guard paper != nil else { return }
        (paper, place) = (nil, nil)
        landed += 1
    }
}

extension View {
    /// On the paper in the list: it is not there until the one that flies has come.
    func landsHere(_ id: Home.ID, _ landing: Landing) -> some View { modifier(LandsHere(id: id, landing: landing)) }
}

private struct LandsHere: ViewModifier {
    let id: Home.ID
    let landing: Landing
    /// Not a state of its own: the page is not to be drawn anew each time that it is scrolled.
    private final class Held { var frame: CGRect? }
    @State private var held = Held()

    func body(content: Content) -> some View {
        content
            .opacity(landing.paper?.id == id ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                held.frame = frame
                if landing.paper?.id == id { landing.place = frame }
            }
            .onChange(of: landing.paper?.id) { if landing.paper?.id == id { landing.place = held.frame } }
    }
}

/// Lies over the tabs.
struct LandingLayer: View {
    let landing: Landing

    var body: some View {
        GeometryReader { screen in
            if let paper = landing.paper {
                Flying(landing: landing, paper: paper, origin: screen.frame(in: .global).origin)
                    .id(paper.id)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .sensoryFeedback(Feel.isInPlace, trigger: landing.landed)
    }

    private struct Flying: View {
        let landing: Landing
        let paper: Landing.Paper
        let origin: CGPoint
        @State private var part = 0.0
        @State private var isLost = false
        @Environment(\.accessibilityReduceMotion) private var reducesMotion

        var body: some View {
            Group {
                switch paper.face {
                case .plan(let page, let address, let office): PlanSheet(page: page, address: address, office: office, comesUp: false)
                case .picture(let picture): Image(uiImage: picture).resizable().background { PaperFace(wide: paper.from.width) }
                }
            }
            .frame(width: paper.from.width, height: paper.from.height)
            .modifier(Flight(from: paper.from, to: landing.place ?? paper.from, part: part))
            .offset(x: -origin.x, y: -origin.y)
            .opacity(isLost ? 0 : 1)
            .onChange(of: landing.place != nil, initial: true) { _, isKnown in
                guard isKnown, part == 0 else { return }
                if reducesMotion { return landing.arrive() }
                withAnimation(Motion.lands, completionCriteria: .logicallyComplete) { part = 1 } completion: { landing.arrive() }
            }
            .task {
                // The list never told of a place, as when one is searching in it. Then the paper is simply put away.
                guard (try? await Task.sleep(for: .seconds(0.7))) != nil, landing.place == nil else { return }
                withAnimation(Motion.closes) { isLost = true } completion: { landing.arrive() }
            }
        }
    }

    private struct Flight: ViewModifier, Animatable {
        let from: CGRect
        let to: CGRect
        var part: Double
        var animatableData: Double { get { part } set { part = newValue } }

        func body(content: Content) -> some View {
            // It is lifted a little from the table on its way.
            let lift: Double = sin(min(max(part, 0), 1) * .pi)
            let size: Double = 1 + (to.width / max(from.width, 1) - 1) * part + lift * 0.03
            let middle = CGPoint(x: from.midX + (to.midX - from.midX) * part, y: from.midY + (to.midY - from.midY) * part - lift * 16)
            content
                .rotation3DEffect(.degrees(lift * 9), axis: (x: 1, y: 0, z: 0), perspective: 0.4)
                .scaleEffect(size)
                .position(middle)
        }
    }
}

// MARK: - The old drawing becomes the new plan

/// The old drawing and the new plan on the same place of the same paper. Above the light it is new, below it is old.
struct OldAndNew: View {
    /// Laid out as the new one, see `Redraws.before(of:)`.
    let old: UIImage
    let new: UIImage
    /// How far down the light has come: 0 is all old, 1 is all new.
    var part: Double

    var body: some View {
        Image(uiImage: new)
            .resizable()
            .scaledToFit()
            .overlay {
                Image(uiImage: old)
                    .resizable()
                    .mask(alignment: .bottom) { Rectangle().scaleEffect(y: 1 - part, anchor: .bottom) }
            }
            .overlay { PaperLight(part: part) }
            .clipped(antialiased: true)
            .background { GeometryReader { PaperFace(wide: $0.size.width) } }
    }
}

/// The warm light itself, as wide as the paper. It is also what goes over the old drawing while the web draws.
struct PaperLight: View, Animatable {
    /// How far down the paper it is.
    var part: Double
    var animatableData: Double { get { part } set { part = newValue } }

    var body: some View {
        GeometryReader { paper in
            VStack(spacing: 0) {
                LinearGradient(
                    stops: [.init(color: .clear, location: 0), .init(color: Color.ritbySignal.opacity(0.14), location: 0.55), .init(color: Color.ritbySignal.opacity(0.6), location: 1)],
                    startPoint: .top, endPoint: .bottom
                )
                Rectangle().fill(Color.ritbyBronze).frame(height: 1.5)
            }
            .frame(height: paper.size.height * 0.2)
            .offset(y: paper.size.height * (part - 0.2))
            // It comes in at the top and goes out at the bottom.
            .opacity(max(0, min(1, part / 0.04, (1 - part) / 0.04)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Over an old drawing for as long as the web is drawing it: the light goes down over the paper, again and again.
struct PassingLight: View {
    @State private var part = 0.0
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        PaperLight(part: part)
            .onAppear {
                guard !reducesMotion else { return }
                withAnimation(.easeInOut(duration: 3.4).repeatForever(autoreverses: false)) { part = 1 }
            }
    }
}

/// Played once, when the plan is there: the light goes down over the paper. Where the old one does not lie as the new one does,
/// the paper is turned over instead.
struct BecomesNew: View {
    let old: UIImage
    let new: UIImage
    /// The two can be laid over each other.
    var liesTheSame = true
    var onDone: () -> Void = {}

    @State private var part = 0.0
    @State private var isDone = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        Group {
            if liesTheSame, !reducesMotion {
                OldAndNew(old: old, new: new, part: part)
            } else if !reducesMotion {
                TurnedPaper(old: old, new: new, part: part)
            } else {
                Image(uiImage: new).resizable().scaledToFit()
            }
        }
        .sensoryFeedback(Feel.isInPlace, trigger: isDone)
        .task {
            if !reducesMotion { try? await Task.sleep(for: .milliseconds(350)) }
            guard !isDone, !Task.isCancelled else { return }
            withAnimation(liesTheSame ? Motion.becomesNew : .spring(duration: 0.8), completionCriteria: .logicallyComplete) { part = 1 } completion: {
                isDone = true
                onDone()
            }
        }
    }
}

/// Two sides of one paper.
private struct TurnedPaper: View, Animatable {
    let old: UIImage
    let new: UIImage
    var part: Double
    var animatableData: Double { get { part } set { part = newValue } }

    var body: some View {
        let isOver = part >= 0.5
        Image(uiImage: isOver ? new : old)
            .resizable()
            .scaledToFit()
            .background { GeometryReader { PaperFace(wide: $0.size.width) } }
            .rotation3DEffect(.degrees(part * 180 - (isOver ? 180 : 0)), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .scaleEffect(1 - sin(part * .pi) * 0.06)
    }
}

// MARK: - The floors of a house

/// The floors side by side, the lowest first, with the next one just in sight. One swipes, or presses a name. With a single floor
/// there is only its paper.
struct FloorPapers<Floor: Identifiable, Paper: View>: View {
    let floors: [Floor]
    /// Nil is the first.
    @Binding var shown: Floor.ID?
    let name: (Floor) -> String
    @ViewBuilder let paper: (Floor) -> Paper

    var body: some View {
        if floors.count == 1 {
            paper(floors[0])
        } else {
            VStack(spacing: 14) {
                GeometryReader { place in
                    // As large as they can be with a part of the next in sight.
                    let wide = min(place.size.width * 0.78, place.size.height * PlanSheet.shape)
                    ScrollView(.horizontal) {
                        HStack(spacing: 14) {
                            ForEach(floors) { floor in
                                paper(floor)
                                    .frame(width: wide, height: place.size.height)
                                    .scrollTransition(.interactive, axis: .horizontal) { paper, phase in
                                        paper.scaleEffect(1 - abs(phase.value) * 0.06).opacity(1 - abs(phase.value) * 0.45)
                                    }
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .contentMargins(.horizontal, (place.size.width - wide) / 2, for: .scrollContent)
                    .scrollTargetBehavior(.viewAligned)
                    .scrollPosition(id: $shown)
                    .scrollIndicators(.hidden)
                    .scrollClipDisabled()
                }
                names
            }
            .sensoryFeedback(Feel.passes, trigger: shown)
        }
    }

    private var names: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 22) {
                ForEach(floors) { floor in
                    let isShown = floor.id == shown ?? floors[0].id
                    Button { withAnimation(Motion.opens) { shown = floor.id } } label: {
                        Text(name(floor))
                            .fontWeight(isShown ? .medium : .regular)
                            .foregroundStyle(isShown ? Color.ritbyInk : Color.ritbySoft)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isShown ? .isSelected : [])
                }
            }
            .animation(Motion.says, value: shown)
            .padding(.horizontal, 4)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
}

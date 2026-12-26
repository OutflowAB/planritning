import SwiftUI

/// The panel that comes up from below when something on the sheet has been pressed. The sheet stays in sight above it and can be
/// pressed all the while, so that three questions are three presses and not nine.
struct SheetQuestions: ViewModifier {
    @Binding var steps: SheetSteps
    @Binding var asked: SheetTarget?
    let isOnTheGround: Bool
    /// What the panel is about, also while it goes down.
    @State private var last: SheetTarget?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding { asked != nil } set: { if !$0 { asked = nil } }) {
                if let about = asked ?? last { SheetPanel(steps: $steps, asked: $asked, about: about, isOnTheGround: isOnTheGround) }
            }
            .onChange(of: asked, initial: true) { if let asked { last = asked } }
    }

    static func name(of target: SheetTarget) -> String {
        switch target {
        case .door: "Dörr"
        case .window: "Fönster"
        case .unseen, .room, .outdoors: ""
        }
    }
}

/// What stands in the panel. Apart from how it comes up, so that it can be looked at by itself.
struct SheetPanel: View {
    @Binding var steps: SheetSteps
    @Binding var asked: SheetTarget?
    let about: SheetTarget
    let isOnTheGround: Bool
    @State private var high = 260.0
    /// The room has got its name, but no walls to be a balcony with.
    @State private var isWithoutWalls = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { inside }
                .padding(EdgeInsets(top: 20, leading: 22, bottom: 14, trailing: 22))
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { high = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .tint(Color.ritbyInk)
        .presentationDetents([.height(high)])
        .presentationBackgroundInteraction(.enabled)
        .presentationDragIndicator(.hidden)
        .presentationBackground { SheetPanelGround() }
        .preferredColorScheme(.dark)
        .onChange(of: about) { isWithoutWalls = false }
    }

    @ViewBuilder private var inside: some View {
        switch about {
        case .unseen(let wall) where steps.now.unseen.contains(wall) || steps.now.answered.contains(wall): unseen(wall)
        case .door(let index) where steps.now.scan.doors.indices.contains(index): way(steps.now.scan.doors[index])
        case .window(let index) where steps.now.scan.windows.indices.contains(index): way(steps.now.scan.windows[index])
        case .room(let index) where steps.now.scan.rooms.indices.contains(index): room(index)
        case .outdoors(let index) where steps.now.outdoors.indices.contains(index): outdoors(index)
        // It has just been answered, and the panel is on its way down.
        default: Color.clear.frame(height: 200)
        }
    }

    private func title(_ words: String, _ beside: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(words)
                .font(.title2.weight(.medium))
                .foregroundStyle(Color.ritbyInk)
                .accessibilityAddTraits(.isHeader)
            if let beside { Text(beside).font(.body).foregroundStyle(Color.ritbySoft).monospacedDigit() }
            Spacer(minLength: 8)
            Button("Stäng", systemImage: "xmark") { asked = nil }
                .labelStyle(.iconOnly)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.ritbyInk)
                .frame(width: 34, height: 34)
                .background(Color.ritbyGlass, in: Circle())
                .contentShape(Circle().inset(by: -8))
                .buttonStyle(.plain)
        }
    }

    // MARK: What nobody has seen

    private func unseen(_ wall: Int) -> some View {
        let answers = steps.now.answers(for: wall), marked = steps.now.answer(to: wall) ?? answers.likely
        return Group {
            title("Vad är det här?", Metres.words(steps.now.length(of: wall)))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                ForEach(answers.all) { answer in
                    Button { say(answer, about: wall) } label: {
                        VStack(spacing: 9) {
                            AnswerPicture(answer: answer).frame(width: 92, height: 38)
                            Text(answer.words).font(.body.weight(.medium)).foregroundStyle(Color.ritbyInk)
                        }
                        .frame(maxWidth: .infinity, minHeight: 92)
                    }
                    .buttonStyle(SheetChoice(isMarked: answer == marked))
                }
            }
        }
    }

    private func say(_ answer: UnseenAnswer, about wall: Int) {
        let next = steps.now.answering(wall, answer)
        // Also when it has grown together with the one round the corner.
        let isNew = next.outdoors.count >= max(1, steps.now.outdoors.count) && next.outdoors.last != steps.now.outdoors.last
        steps.take(next)
        // The balcony is there with the measures a balcony usually has, and is pulled to those it has.
        asked = isNew ? .outdoors(next.outdoors.count - 1) : nil
    }

    // MARK: Outside a door or a window

    private func way(_ opening: ScanPlan.Opening) -> some View {
        Group {
            title(SheetQuestions.name(of: about), Metres.words(opening.width))
            VStack(spacing: 10) {
                ForEach([Outdoors.balcony] + (isOnTheGround ? [Outdoors.terrace] : []), id: \.self) { name in
                    Button("\(name) utanför") {
                        guard let next = steps.now.placing(name, outside: opening) else { return }
                        steps.take(next)
                        asked = .outdoors(next.outdoors.count - 1)
                    }
                    .buttonStyle(.ritbyQuiet)
                }
            }
        }
    }

    // MARK: The balcony itself

    private func outdoors(_ index: Int) -> some View {
        let there = steps.now.outdoors[index]
        func change(isTerrace: Bool? = nil, isGlazed: Bool? = nil) {
            steps.take(steps.now.changing(index, to: there.being(isTerrace: isTerrace, isGlazed: isGlazed)))
        }
        return Group {
            title(there.name)
            if isOnTheGround || there.isTerrace {
                Picker("Vad det är", selection: Binding { there.isTerrace } set: { change(isTerrace: $0) }) {
                    Text(Outdoors.balcony).tag(false)
                    Text(Outdoors.terrace).tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            Toggle("Inglasad", isOn: Binding { there.isGlazed } set: { change(isGlazed: $0) })
                .font(.body)
                .foregroundStyle(Color.ritbyInk)
                .tint(Color.ritbyBronze)
                .frame(minHeight: 44)
            Button("Ta bort", role: .destructive) {
                asked = nil
                steps.take(steps.now.removingOutdoors(index))
            }
            .buttonStyle(.ritbyQuiet)
        }
    }

    // MARK: What the room is

    /// The names most rooms have, as in the web's drawing tool (lib/floorplan/room-names.ts).
    private static let usualNames = [
        "Kök", "Vardagsrum", "Sovrum", "Hall", "Badrum", "WC", "Klk", "Allrum", "Matplats", "Tvätt", "Förråd", "Kontor", "Entré",
    ]

    private func room(_ index: Int) -> some View {
        let room = steps.now.scan.rooms[index]
        return Group {
            title("Vad är det för rum?")
            if isWithoutWalls {
                Text("Ingen vägg syntes mellan \(Outdoors(name: room.name, outline: [], isGlazed: false).isTerrace ? "altanen" : "balkongen") och rummet innanför. Kanten ritar du på datorn.")
                    .font(.body)
                    .foregroundStyle(Color.ritbySignal)
                    .fixedSize(horizontal: false, vertical: true)
            }
            InRows(spacing: 8) {
                ForEach(Self.usualNames + Outdoors.names(onTheGround: isOnTheGround), id: \.self) { name in
                    Button(name) { call(index, name) }
                        .buttonStyle(SheetWord(isChosen: name == room.name))
                }
            }
        }
    }

    private func call(_ index: Int, _ name: String) {
        let next = steps.now.naming(index, name)
        let isOut = next.outdoors.count > steps.now.outdoors.count
        steps.take(next)
        isWithoutWalls = Outdoors.isOutdoors(name) && !isOut
        if !isWithoutWalls { asked = isOut ? .outdoors(next.outdoors.count - 1) : nil }
    }
}

/// The table, as it is under the lower part of a page.
struct SheetPanelGround: View {
    var body: some View {
        Color(red: 0.149, green: 0.15, blue: 0.157)
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
            .ignoresSafeArea()
    }
}

/// "Ångra", for the page's own row of buttons. It is not there before there is something to undo.
struct SheetUndo: View {
    @Binding var steps: SheetSteps

    var body: some View {
        if steps.canUndo {
            Button("Ångra", systemImage: "arrow.uturn.backward") { steps.undo() }
        }
    }
}

/// One of the large choices. The likely one comes first and has an edge round it, or the one that was given when it is asked again.
private struct SheetChoice: ButtonStyle {
    let isMarked: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.ritbyGlass, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                if isMarked { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.ritbySignal, lineWidth: 1.5) }
            }
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

private struct SheetWord: ButtonStyle {
    let isChosen: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body)
            .foregroundStyle(isChosen ? Color.white : Color.ritbyInk)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(isChosen ? Color.ritbyBronze : Color.ritbyGlass, in: Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// Words side by side, and on the next row when there is no more room.
private struct InRows: Layout {
    let spacing: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let places = places(in: proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? places.map(\.maxX).max() ?? 0, height: places.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, place) in zip(subviews, places(in: bounds.width, subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: ProposedViewSize(place.size))
        }
    }

    private func places(in width: Double, _ subviews: Subviews) -> [CGRect] {
        var (x, y, tall) = (0.0, 0.0, 0.0)
        return subviews.map { subview in
            let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { (x, y, tall) = (0, y + tall + spacing, 0) }
            defer { (x, tall) = (x + size.width + spacing, max(tall, size.height)) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

/// The four answers as they are drawn on a plan.
private struct AnswerPicture: View {
    let answer: UnseenAnswer

    var body: some View {
        Canvas { context, size in draw(context, size) }
            .accessibilityHidden(true)
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let (thick, wall) = (10.0, answer == .balcony ? 8.0 : (size.height - 10) / 2)
        let line = CGRect(x: 0, y: wall, width: size.width, height: thick)
        func ink(_ from: Double, _ to: Double) {
            context.fill(Path(CGRect(x: from, y: line.minY, width: to - from, height: thick)), with: .color(.ritbyInk))
        }
        func glass(_ from: Double, _ to: Double) {
            let pane = CGRect(x: from, y: line.minY + 0.75, width: to - from, height: thick - 1.5)
            context.stroke(Path(pane), with: .color(.ritbyInk), lineWidth: 1.5)
            var middle = Path()
            middle.move(to: CGPoint(x: pane.minX, y: pane.midY))
            middle.addLine(to: CGPoint(x: pane.maxX, y: pane.midY))
            context.stroke(middle, with: .color(.ritbyInk.opacity(0.7)), lineWidth: 1)
        }
        let edge = 14.0
        switch answer {
        case .wall: ink(0, size.width)
        case .window:
            ink(0, edge)
            glass(edge, size.width - edge)
            ink(size.width - edge, size.width)
        case .open:
            ink(0, edge)
            ink(size.width - edge, size.width)
        case .balcony:
            ink(0, edge)
            let door = 17.0, out = line.maxY
            glass(edge + door, size.width - edge)
            ink(size.width - edge, size.width)
            var swing = Path()
            swing.move(to: CGPoint(x: edge, y: out))
            swing.addLine(to: CGPoint(x: edge, y: out + door))
            swing.addArc(center: CGPoint(x: edge, y: out), radius: door, startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
            context.stroke(swing, with: .color(.ritbyInk.opacity(0.8)), lineWidth: 1.2)
            var rail = Path()
            rail.addLines([CGPoint(x: 5, y: out), CGPoint(x: 5, y: size.height - 1), CGPoint(x: size.width - 5, y: size.height - 1), CGPoint(x: size.width - 5, y: out)])
            context.stroke(rail, with: .color(.ritbyInk.opacity(0.8)), lineWidth: 1.2)
        }
    }
}

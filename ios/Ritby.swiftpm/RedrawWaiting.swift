import SwiftUI

/// An old drawing on the table.
struct TablePaper: Identifiable {
    var id: UUID
    /// "Våning 1", in a home with several.
    var name: String
    /// Nil until it has been fetched.
    var picture: UIImage?
    var isBeingDrawn = false
}

/// The table where the old papers lie, from the moment that they are photographed and until the web has drawn them. The papers stay
/// where they are, and only what is said under them changes.
struct RedrawTable<Foot: View>: View {
    let papers: [TablePaper]
    @Binding var shown: UUID?
    /// It is still on its way here.
    let isHidden: Bool
    /// Where on the screen the paper lies.
    let onPlace: (CGRect) -> Void
    @ViewBuilder var foot: Foot

    var body: some View {
        RitbyPage(top: 0) {
            FloorPapers(floors: papers, shown: $shown, name: \.name) { paper in
                OnTable(paper: paper, onPlace: onPlace)
                    .accessibilityElement()
                    .accessibilityLabel(papers.count > 1 ? "Den gamla ritningen, \(paper.name)" : "Den gamla ritningen")
                    .accessibilityAddTraits(.isImage)
            }
            .opacity(isHidden ? 0 : 1)
            .frame(minHeight: 200, maxHeight: .infinity)
            .padding(EdgeInsets(top: 6, leading: 0, bottom: 18, trailing: 0))
            // As high whatever is said, and as high as in `ReviewView`, so that the paper lies still.
            VStack(spacing: 0) { foot }
                .frame(maxWidth: .infinity, minHeight: 156, alignment: .top)
                .opacity(isHidden ? 0 : 1)
        }
    }

    private struct OnTable: View {
        let paper: TablePaper
        let onPlace: (CGRect) -> Void

        var body: some View {
            ZStack {
                if let picture = paper.picture {
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFit()
                        .overlay { if paper.isBeingDrawn { PassingLight() } }
                        .clipShape(.rect(cornerRadius: 3))
                        .background { GeometryReader { PaperFace(wide: $0.size.width) } }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onPlace($0) }
                } else {
                    PaperFace().aspectRatio(PlanSheet.shape, contentMode: .fit).opacity(0.12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// One sentence under the paper, and what one can do about it.
struct TableWords<Buttons: View>: View {
    let words: String
    @ViewBuilder var buttons: Buttons

    var body: some View {
        VStack(spacing: 6) {
            Text(words)
                .font(.body)
                .foregroundStyle(Color.ritbyInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 12)
            buttons
        }
        .transition(.opacity)
    }
}

/// While a picture is fetched, for one that takes its time.
struct SlowWords: View {
    let words: String
    @State private var isSlow = false

    var body: some View {
        Text(words)
            .foregroundStyle(Color.ritbySoft)
            .opacity(isSlow ? 1 : 0)
            .task {
                guard (try? await Task.sleep(for: .seconds(0.7))) != nil else { return }
                withAnimation(Motion.says) { isSlow = true }
            }
    }
}

/// Under a paper that the web is drawing: the address, how far it has come, and for a moment the way to one more floor. One may
/// leave whenever one likes.
struct RedrawWaiting: View {
    let workspace: Workspace
    let house: Redraws.House
    let floor: Redraws.Floor
    let onAddress: () -> Void
    let onSignIn: () -> Void
    /// Below the others, or above them.
    let onAnother: (Bool) -> Void
    let onRetake: () -> Void

    @State private var isChoosingFloor = false
    @State private var hasChosen = false
    private var redraws: Redraws { workspace.redraws }

    var body: some View {
        Group {
            if case .failed(let why) = floor.step {
                TableWords(words: why) {
                    Button("Försök igen") { redraws.tryAgain(floor.id) }.buttonStyle(.ritbyMain)
                    Button("Ta om bilden", action: onRetake).buttonStyle(.ritbyWords)
                }
            } else if let message = redraws.message {
                TableWords(words: message) {
                    if workspace.sync.login == nil {
                        Button("Logga in", action: onSignIn).buttonStyle(.ritbyMain)
                    } else if !workspace.access.isClosed {
                        Button("Försök igen", action: redraws.goOn).buttonStyle(.ritbyWords)
                    }
                }
            } else {
                VStack(spacing: 0) {
                    address
                    progress
                    if redraws.growing.contains(house.id) { another.transition(.opacity) }
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.says, value: redraws.message)
        .animation(Motion.says, value: floor.step)
        .animation(Motion.says, value: redraws.growing)
    }

    /// Written while one waits, so that nothing has to be filled in before.
    private var address: some View {
        Button(action: onAddress) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(house.address ?? "Skriv adressen")
                    .font(.title2)
                    .foregroundStyle(house.address == nil ? Color.ritbySoft : Color.ritbyInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Image(systemName: "pencil")
                    .font(.body)
                    .foregroundStyle(Color.ritbySoft)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(house.address.map { "Adress, \($0)" } ?? "Skriv adressen")
    }

    private var progress: some View {
        TimelineView(.periodic(from: .now, by: 3)) { now in
            VStack(spacing: 4) {
                Text(says)
                    .font(.body)
                    .foregroundStyle(Color.ritbyInk)
                    .contentTransition(.numericText())
                    .animation(Motion.says, value: says)
                Text(meanwhile(at: now.date))
                    .font(.subheadline)
                    .foregroundStyle(Color.ritbySoft)
                    .contentTransition(.opacity)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.updatesFrequently)
        }
        .padding(.top, 6)
    }

    /// The web's own words, as soon as it has said any.
    private var says: String {
        if let current = redraws.current, current != floor.id { return "Väntar på sin tur" }
        if let words = redraws.says { return words }
        if case .drawing(let since) = floor.step, redraws.sent == nil, Date.now.timeIntervalSince(since) > 3 { return "Ritar om planritningen" }
        // Only for a line so slow that one wonders.
        if let sent = redraws.sent, sent > 0.02, sent < 0.98 { return "Skickar bilden, \(Int(sent * 100)) %" }
        return "Skickar bilden"
    }

    private func meanwhile(at now: Date) -> String {
        guard case .drawing(let since) = floor.step, redraws.sent == nil else { return " " }
        let left = redraws.usualSeconds.map { $0 - now.timeIntervalSince(since) }
        let when = switch left {
        case nil: ""
        case let left? where left > 90: "Klar om ungefär \(Int((left / 60).rounded())) minuter. "
        case let left? where left > 40: "Klar om ungefär en minut. "
        default: "Strax klar. "
        }
        return when + "Ni kan stänga, den ritas klar ändå."
    }

    private var another: some View {
        Button {
            // From here there is no hurry.
            redraws.holdOn(house.id)
            (isChoosingFloor, hasChosen) = (true, false)
        } label: { Label("En våning till", systemImage: "plus") }
            .buttonStyle(.ritbyWords)
            .padding(.top, 8)
            .confirmationDialog("En våning till", isPresented: $isChoosingFloor, titleVisibility: .visible) {
                Button("En trappa upp") { photograph(below: false) }
                Button("En trappa ner") { photograph(below: true) }
                Button("Avbryt", role: .cancel) {}
            }
            // Also for a press beside the question.
            .onChange(of: isChoosingFloor) { if !isChoosingFloor, !hasChosen { redraws.waitForMore(house.id, seconds: 3) } }
    }

    private func photograph(below: Bool) {
        hasChosen = true
        redraws.holdOn(house.id)
        onAnother(below)
    }
}

/// Pages of a file, or several pictures: those that are to be drawn are pressed in order, the lowest floor first.
struct ChoosePages: View {
    let sources: [PaperSource]
    let onChosen: ([PaperSource]) -> Void

    /// Pictures have been chosen once already, in an order of their own. The pages of a file have not.
    private let isPicked: Bool
    @State private var chosen: [Int]
    @State private var papers: [Int: UIImage] = [:]
    /// Those that the phone can make nothing of.
    @State private var broken: Set<Int> = []
    @Environment(\.dynamicTypeSize) private var textSize

    init(sources: [PaperSource], onChosen: @escaping ([PaperSource]) -> Void) {
        (self.sources, self.onChosen) = (sources, onChosen)
        isPicked = sources.allSatisfy { if case .data = $0 { true } else { false } }
        _chosen = State(initialValue: isPicked ? Array(sources.indices) : [])
    }

    var body: some View {
        VStack(spacing: 0) {
            pages
            Button(chosen.count > 1 ? "Rita om \(chosen.count) våningar" : "Rita om") { onChosen(chosen.map { sources[$0] }) }
                .buttonStyle(.ritbyMain)
                .contentTransition(.numericText())
                .disabled(chosen.isEmpty || !chosen.allSatisfy { papers[$0] != nil })
                .padding(EdgeInsets(top: 12, leading: 26, bottom: 16, trailing: 26))
        }
        .sensoryFeedback(Feel.passes, trigger: chosen)
        .task {
            for number in sources.indices where papers[number] == nil {
                let paper = await sources[number].small(700)
                guard !Task.isCancelled else { return }
                withAnimation(Motion.says) {
                    papers[number] = paper
                    if paper == nil {
                        broken.insert(number)
                        chosen.removeAll { $0 == number }
                    }
                }
            }
        }
    }

    private var pages: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                RitbyHeading("Välj våningar")
                Text(isPicked ? "Den lägsta våningen ska vara först. Tryck på en bild för att ta bort eller lägga till den." : "Tryck på dem i ordning, med den lägsta först.")
                    .foregroundStyle(Color.ritbySoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(EdgeInsets(top: 0, leading: 26, bottom: 22, trailing: 26))
            let columns = Array(repeating: GridItem(.flexible(), spacing: 22, alignment: .top), count: textSize.isAccessibilitySize ? 1 : 2)
            LazyVGrid(columns: columns, spacing: 30) {
                ForEach(sources.indices, id: \.self) { number in page(number) }
            }
            .padding(EdgeInsets(top: 0, leading: 26, bottom: 24, trailing: 26))
        }
        // They go out of sight before they reach the button.
        .mask { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 26) } }
    }

    private func page(_ number: Int) -> some View {
        let order = chosen.firstIndex(of: number)
        return Button {
            withAnimation(Motion.says) { if let order { chosen.remove(at: order) } else { chosen.append(number) } }
        } label: {
            VStack(spacing: 14) {
                // As much room for a paper that lies as for one that stands, so that the words come in line.
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay(alignment: .bottom) {
                        if let paper = papers[number] {
                            Image(uiImage: paper)
                                .resizable()
                                .scaledToFit()
                                .background { GeometryReader { PaperFace(wide: $0.size.width) } }
                                .overlay {
                                    Rectangle().strokeBorder(Color.ritbySignal, lineWidth: 3).padding(-3).opacity(order == nil ? 0 : 1)
                                }
                                .transition(.opacity)
                        }
                    }
                    .accessibilityHidden(true)
                Text(broken.contains(number) ? "Går inte att läsa" : order.map { chosen.count > 1 ? "Våning \($0 + 1)" : "Ritas om" } ?? "\(isPicked ? "Bild" : "Sida") \(number + 1)")
                    .fontWeight(order == nil ? .regular : .medium)
                    .foregroundStyle(order == nil ? Color.ritbySoft : Color.ritbyInk)
                    .contentTransition(.opacity)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(broken.contains(number))
        .accessibilityAddTraits(order == nil ? [] : .isSelected)
    }
}

/// The address of a drawing. It is seldom made in the home itself, so the phone's place is asked about only when somebody wants it.
struct AddressOfDrawing: View {
    let address: String
    let onDone: (String) -> Void

    @State private var finder = AddressFinder()
    @State private var isLooking = false
    @State private var isLost = false

    var body: some View {
        AddressView(address: finder.suggestion ?? address, near: finder.place, onDone: onDone)
            // What has been found is written in the field, and is put right there.
            .id(finder.suggestion)
            .safeAreaInset(edge: .bottom) {
                Button(action: look) {
                    Label(isLost ? "Ingen adress hittades här" : isLooking ? "Letar efter adressen" : "Använd adressen där ni är", systemImage: "location")
                }
                .buttonStyle(.ritbyWords)
                .disabled(isLooking || isLost)
                .opacity(finder.suggestion == nil ? 1 : 0)
                .padding(.horizontal, 26)
            }
            .onDisappear { finder.end() }
    }

    private func look() {
        isLooking = true
        Task {
            await finder.begin()
            try? await Task.sleep(for: .seconds(8))
            finder.end()
            (isLooking, isLost) = (false, finder.suggestion == nil)
        }
    }
}

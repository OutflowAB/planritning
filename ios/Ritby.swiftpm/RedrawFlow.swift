import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// What the full screen opens with: a drawing to photograph, or a home whose drawings are on their way.
enum Redrawing: Identifiable {
    case new
    /// A picture or a file that there is already. The camera is not opened, and the phone is not asked for it.
    case photos, files
    case kept(Redraws.House.ID)

    var id: String { if case .kept(let house) = self { house.uuidString } else { "new" } }
    var isNew: Bool { if case .kept = self { false } else { true } }
}

/// From an old drawing to a new plan. The camera first, with pictures and files one press away. The paper is lifted out of the
/// picture at once and laid on the table, and the phone looks at it on the way there. A good one goes on by itself.
struct RedrawFlow: View {
    let workspace: Workspace
    /// The last floor is approved, and its paper goes to its place among the plans.
    let onApproved: (Landing.Paper) -> Void

    private enum Page: Equatable { case camera, choosing, table }
    /// What the next picture is of.
    private enum Aim { case home, floor(below: Bool), again(Redraws.Floor.ID) }
    /// A picture that is being looked at.
    private struct Looked {
        var id = UUID()
        var paper: LaidPaper
        /// Nil until the phone has looked at it.
        var verdict: LaidPaper.Verdict?
        /// Where it lay on the screen, from the top left and round. Only one from the camera did.
        var corners: [CGPoint]?
    }

    @State private var page: Page
    @State private var aim = Aim.home
    /// Nil until the pictures have been handed over.
    @State private var house: Redraws.House.ID?
    /// Pages of files to choose among.
    @State private var choices: [PaperSource] = []
    /// Not looked at yet, the lowest floor first.
    @State private var sources: [PaperSource] = []
    @State private var looked: Looked?
    /// Nothing wrong with them, or used anyway.
    @State private var ready: [OldPicture] = []
    /// It is on its way from the camera's picture to the table.
    @State private var isLifted = false
    @State private var part = 0.0
    @State private var place = CGRect.zero
    @State private var isAsking = false
    @State private var isFull = false
    @State private var isPickingPhotos = false
    @State private var isPickingFiles = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var trouble: String?
    /// The same thing once more, where that may help.
    @State private var again: (() -> Void)?
    /// Opened to choose a picture or a file, and not for the camera. Whoever chooses none is back where they were.
    private let picks: Redrawing?
    /// Something has been chosen and is on its way here.
    @State private var isFetching = false
    /// Counts what has been begun and left. A camera that has given a picture stands still, and begins anew for the next, and what
    /// was fetched for one that has been left is not shown.
    @State private var tries = 0
    /// So that a press more does not send the same picture twice.
    @State private var isPassing = false
    /// The pictures of the home's floors, for as long as one looks at them.
    @State private var papers: [Redraws.Floor.ID: UIImage] = [:]
    @State private var shown: Redraws.Floor.ID?
    @State private var isWritingAddress = false
    @State private var isSigningIn = false
    @State private var isDiscarding = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private var redraws: Redraws { workspace.redraws }
    private var home: Redraws.House? { house.flatMap { id in redraws.houses.first { $0.id == id } } }

    init(workspace: Workspace, start: Redrawing, onApproved: @escaping (Landing.Paper) -> Void) {
        (self.workspace, self.onApproved) = (workspace, onApproved)
        switch start {
        case .new: (_page, picks) = (State(initialValue: .camera), nil)
        case .photos, .files: (_page, picks) = (State(initialValue: .table), start)
        case .kept(let house): (_house, _page, picks) = (State(initialValue: house), State(initialValue: .table), nil)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RitbyGround()
                switch page {
                case .camera:
                    PaperCamera(title: title, onTook: took, onPhotos: { isPickingPhotos = true }, onFiles: { isPickingFiles = true })
                        .id(tries)
                        .transition(.opacity)
                case .choosing:
                    ChoosePages(sources: choices, onChosen: begin)
                        .transition(.opacity)
                case .table:
                    if looked == nil, let home, let floor = home.floors.first(where: \.isReady) {
                        ReviewView(workspace: workspace, house: home.id, floor: floor.id, onApproved: approved, onSentBack: {})
                            .id(floor.id)
                            .transition(.opacity)
                    } else {
                        table.transition(.opacity)
                    }
                }
            }
            .animation(Motion.says, value: page)
            .animation(Motion.says, value: home?.floors.first(where: \.isReady)?.id)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Stäng", systemImage: "xmark", action: close) }
                if page == .table, looked == nil, let home, !home.floors.contains(where: \.isReady) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("Mer", systemImage: "ellipsis") {
                            Button("Ta bort ritningen", systemImage: "trash", role: .destructive) { isDiscarding = true }
                        }
                    }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .overlay { flying }
        .tint(Color.ritbyInk)
        .preferredColorScheme(.dark)
        .photosPicker(
            isPresented: $isPickingPhotos, selection: $picked, maxSelectionCount: isOnlyOne ? 1 : 10, selectionBehavior: .ordered, matching: .images
        )
        .fileImporter(isPresented: $isPickingFiles, allowedContentTypes: [.pdf, .image], allowsMultipleSelection: !isOnlyOne) { answer in
            if case .success(let files) = answer, !files.isEmpty { open(files) }
        }
        .onChange(of: picked) { if !picked.isEmpty { fetch(picked) } }
        .task {
            switch picks {
            case .photos: isPickingPhotos = true
            case .files: isPickingFiles = true
            default: break
            }
        }
        .onChange(of: isPickingPhotos || isPickingFiles) { _, isPicking in if !isPicking { goBackIfNothing() } }
        .alert(trouble ?? "", isPresented: Binding { trouble != nil } set: { if !$0 { trouble = nil } }) {
            if let again {
                Button("Försök igen", action: again)
                Button("Avbryt", role: .cancel) { if picks == nil { page = .camera } else { dismiss() } }
            } else {
                Button("OK") {}
            }
        }
        .confirmationDialog("Vill du ta bort ritningen?", isPresented: $isDiscarding, titleVisibility: .visible) {
            Button("Ta bort", role: .destructive) {
                house.map(redraws.discard)
                dismiss()
            }
            Button("Avbryt", role: .cancel) {}
        } message: { Text("Då blir det ingen ny planritning av den.") }
        .sheet(isPresented: $isWritingAddress) {
            // The phone's place is not asked for: a drawing is seldom photographed in the home itself.
            AddressView(address: home?.address ?? "", near: nil) { written in house.map { redraws.rename($0, to: written.isEmpty ? nil : written) } }
        }
        .sheet(isPresented: $isSigningIn, onDismiss: redraws.goOn) { SignInView(sync: workspace.sync) }
        .sensoryFeedback(Feel.isPoor, trigger: fault) { _, fault in fault != nil }
        .task(id: home?.floors.map(\.id)) { await bringPapers() }
    }

    // MARK: - The table

    /// What is wrong with the picture that lies there. Said when it has landed.
    private var fault: PaperFault? { isLifted || isAsking || isFull ? nil : looked?.verdict?.faults.first }

    private var table: some View {
        RedrawTable(papers: onTable, shown: $shown, isHidden: isLifted, onPlace: { place = $0 }) {
            if let looked {
                if isFull {
                    TableWords(words: "Det finns inte plats för ritningen i telefonen. Frigör lite plats och försök igen.") {
                        Button("Försök igen", action: handOver).buttonStyle(.ritbyMain)
                    }
                } else if isAsking {
                    asksForYes(ready.count, handOver)
                } else if let fault {
                    TableWords(words: fault.words) {
                        Button("Ta om") { retake() }.buttonStyle(.ritbyMain)
                        Button("Använd ändå") { pass(looked) }.buttonStyle(.ritbyWords)
                    }
                } else if looked.verdict == nil {
                    SlowWords(words: "Tittar på bilden")
                }
            } else if let home, !redraws.isAllowed, workspace.access.isSignedIn, home.floors.contains(where: { $0.step == .waits }) {
                // It was begun before somebody signed out.
                asksForYes(home.floors.count) {}
            } else if let home, let floor = home.floors.first(where: { $0.id == shown }) ?? home.floors.first(where: { !$0.isApproved }) {
                RedrawWaiting(
                    workspace: workspace, house: home, floor: floor, onAddress: { isWritingAddress = true }, onSignIn: { isSigningIn = true },
                    onAnother: { photograph(.floor(below: $0)) },
                    onRetake: { photograph(.again(floor.id)) }
                )
            } else if picks == nil || isFetching {
                SlowWords(words: "Hämtar bilden")
            }
        }
    }

    /// Asked before the first picture goes away, and again when somebody has signed out (App Review Guidelines, 5.1.2).
    private func asksForYes(_ count: Int, _ onYes: @escaping () -> Void) -> some View {
        TableWords(words: "Ritby ritar om \(count > 1 ? "bilderna" : "bilden") åt dig, med hjälp av en extern AI-tjänst.") {
            Button("Godkänn och fortsätt") {
                redraws.allow()
                onYes()
            }
            .buttonStyle(.ritbyMain)
            Link("Så hanterar vi uppgifter", destination: workspace.access.page("/integritet")).buttonStyle(.ritbyWords)
        }
    }

    /// The empty place on the table while a picture is fetched.
    private static let nothing = UUID()

    private var onTable: [TablePaper] {
        if let looked { return [TablePaper(id: looked.id, name: "", picture: looked.paper.seen)] }
        guard let home else { return [TablePaper(id: Self.nothing, name: "")] }
        return home.floors.enumerated().filter { !$0.element.isApproved }.map { place, floor in
            TablePaper(id: floor.id, name: "Våning \(place + 1)", picture: papers[floor.id], isBeingDrawn: redraws.current == floor.id && redraws.message == nil)
        }
    }

    /// Between the camera and the table. It lies over everything, for it belongs to neither.
    @ViewBuilder private var flying: some View {
        if isLifted, let looked, let corners = looked.corners, place.width > 0 {
            GeometryReader { screen in
                Image(uiImage: looked.paper.seen)
                    .resizable()
                    .modifier(PaperLifts(from: corners, to: place, origin: screen.frame(in: .global).origin, part: part))
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                withAnimation(Motion.lands, completionCriteria: .logicallyComplete) { part = 1 } completion: {
                    isLifted = false
                    judge()
                }
            }
        }
    }

    private func bringPapers() async {
        guard let home else {
            // Thrown away meanwhile. One that has just been approved is closed by whoever shows this.
            guard house != nil, looked == nil, page == .table, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            return dismiss()
        }
        for floor in home.floors where papers[floor.id] == nil {
            guard let data = redraws.picture(of: floor.id) else { continue }
            papers[floor.id] = await PaperSource.data(data).small()
        }
    }

    // MARK: - From the picture to the table

    private var title: String? { if case .floor(let below) = aim { below ? "En trappa ner" : "En trappa upp" } else { nil } }
    private var isOnlyOne: Bool { if case .again = aim { true } else { false } }

    private func photograph(_ next: Aim) {
        (aim, page) = (next, .camera)
    }

    /// The same picture once more, and what came before it stays.
    private func retake() {
        page = .camera
        looked = nil
    }

    private func close() {
        let isInHand = page != .table || looked != nil
        guard isInHand, let house else { return dismiss() }
        // Back to the floors that there are already.
        (looked, sources, ready, isAsking, isFull, isLifted, aim, page) = (nil, [], [], false, false, false, .home, .table)
        tries += 1
        if redraws.growing.contains(house) { redraws.waitForMore(house, seconds: 3) }
    }

    /// From the camera, whose picture stands still until the paper has been found in it.
    private func took(_ picture: UIImage, _ turns: Int, _ frame: CGRect) {
        Task { await look(at: .picture(picture), turns: turns, frame) }
    }

    /// It is on its way to the table before anything has been said about it, so that the shutter answers at once.
    private func look(at source: PaperSource, turns: Int = 0, _ frame: CGRect? = nil) async {
        let mine = tries
        let paper = await source.laid(turns: turns)
        guard mine == tries else { return }
        guard let paper else { return show(nil) }
        let next = Looked(paper: paper, corners: frame.map { frame in
            paper.corners.map { CGPoint(x: frame.minX + $0.x * frame.width, y: frame.minY + $0.y * frame.height) }
        })
        show(next)
        let verdict = await paper.judged()
        guard looked?.id == next.id else { return }
        looked?.verdict = verdict
        judge()
    }

    private func show(_ next: Looked?) {
        guard let next else {
            (again, trouble) = (nil, "Bilden gick inte att läsa. Välj en annan, eller fota ritningen.")
            (page, looked, sources, ready) = (.camera, nil, [], [])
            tries += 1
            return
        }
        let flies = next.corners != nil && !reducesMotion
        (part, place, isLifted) = (0, flies ? .zero : place, flies)
        (looked, page) = (next, .table)
    }

    /// When it has both landed and been looked at.
    private func judge() {
        guard !isLifted, var now = looked, let verdict = now.verdict else { return }
        if let upright = verdict.upright {
            (now.paper.whole, now.paper.seen) = (upright.whole, upright.seen)
            now.verdict?.upright = nil
            withAnimation(Motion.says) { looked = now }
        }
        if let fault = verdict.faults.first {
            AccessibilityNotification.Announcement(fault.words).post()
        } else {
            pass(now)
        }
    }

    /// On to the next one, or to the web.
    private func pass(_ picture: Looked) {
        guard !isPassing else { return }
        isPassing = true
        let mine = tries
        Task {
            let jpeg = await PaperSource.picture(picture.paper.whole).jpeg()
            isPassing = false
            guard mine == tries else { return }
            guard let jpeg else { return show(nil) }
            let faults = picture.verdict?.faults ?? []
            ready.append(OldPicture(jpeg: jpeg, note: faults.isEmpty ? nil : faults.map(\.rawValue).joined(separator: ",")))
            if sources.isEmpty {
                if redraws.isAllowed { handOver() } else { withAnimation(Motion.says) { isAsking = true } }
            } else {
                await lookAtNext()
            }
        }
    }

    private func lookAtNext() async {
        guard !sources.isEmpty else { return }
        await look(at: sources.removeFirst())
    }

    /// Everything is chosen and looked at. From here it is safe on the phone's disk.
    private func handOver() {
        guard !ready.isEmpty else { return }
        do {
            let lying = looked?.paper.seen, number = ready.count
            let known = Set(home?.floors.map(\.id) ?? [])
            switch aim {
            case .home:
                let new = try redraws.start(ready, address: nil)
                if number == 1 { redraws.waitForMore(new) }
                house = new
            case .floor(let below): if let house { self.house = try redraws.add(ready, to: house, below: below) }
            case .again(let floor):
                papers[floor] = nil
                try redraws.replace(floor, with: ready[0])
            }
            // Somebody who has the page read aloud needs longer to hear that there is a choice.
            if UIAccessibility.isVoiceOverRunning, let house, redraws.growing.contains(house) { redraws.waitForMore(house, seconds: 30) }
            let new = home?.floors.filter { !known.contains($0.id) } ?? []
            // It lies there already, and is not to be fetched from the disk to be seen.
            if number == 1, let floor = new.first?.id ?? shownAgain { papers[floor] = lying }
            shown = new.first?.id ?? shownAgain
            withAnimation(Motion.says) { (looked, ready, isAsking, isFull, aim) = (nil, [], false, false, .home) }
        } catch {
            isFull = true
        }
    }

    private var shownAgain: Redraws.Floor.ID? { if case .again(let floor) = aim { floor } else { nil } }

    private func approved(_ paper: Landing.Paper) {
        // The next floor comes by itself.
        if home == nil { onApproved(paper) } else { shown = nil }
    }

    // MARK: - Pictures and files that there are already

    /// The picker was closed without anything in it being pressed. What was chosen may be told of a moment after it has closed.
    private func goBackIfNothing() {
        guard picks != nil else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            if page == .table, !isFetching, looked == nil, house == nil, trouble == nil, !isPickingPhotos, !isPickingFiles { dismiss() }
        }
    }

    private func fetch(_ chosen: [PhotosPickerItem]) {
        (picked, page, isFetching) = ([], .table, true)
        let mine = tries
        Task {
            var found: [PaperSource] = []
            for item in chosen { if let data = try? await item.loadTransferable(type: Data.self) { found.append(.data(data)) } }
            guard mine == tries else { return }
            guard found.count == chosen.count else {
                // Pictures that lie in iCloud need a network.
                again = { fetch(chosen) }
                trouble = chosen.count == 1 ? "Bilden gick inte att hämta. Kontrollera nätet och försök igen." : "Alla bilder gick inte att hämta. Kontrollera nätet och försök igen."
                return
            }
            choose(found)
        }
    }

    private func open(_ files: [URL]) {
        (page, isFetching) = (.table, true)
        let mine = tries
        Task {
            let found = await PaperSource.all(in: files)
            guard mine == tries else { return }
            guard !found.isEmpty else {
                (page, again, trouble) = (.camera, nil, "Filen gick inte att öppna. Har den ett lösenord? Välj en annan, eller fota ritningen.")
                return
            }
            choose(found)
        }
    }

    /// One goes straight on. Of several the phone cannot know which are plans, nor which floor is the lowest.
    private func choose(_ found: [PaperSource]) {
        if found.count == 1 { begin(found) } else { (choices, page) = (found, .choosing) }
    }

    private func begin(_ chosen: [PaperSource]) {
        (sources, choices) = (isOnlyOne ? Array(chosen.prefix(1)) : chosen, [])
        Task { await lookAtNext() }
    }
}

extension Redraws.Floor {
    var isReady: Bool { if case .ready = step { true } else { false } }
    var isApproved: Bool { if case .approving = step { true } else if case .approved = step { true } else { false } }
}

/// Where a picture of a drawing comes from. It is opened when it is its turn, for ten large pictures at once are more than the
/// phone has room for.
nonisolated enum PaperSource: Sendable {
    case picture(UIImage)
    case data(Data)
    case page(URL, Int)

    private func open() -> UIImage? {
        switch self {
        case .picture(let picture): picture
        case .data(let data): PaperPicture.read(data)
        case .page(let file, let number): PaperPicture.pages(of: file, only: [number]).first
        }
    }

    /// The paper out of its picture. `turns` is how the phone was held, in quarters clockwise.
    @concurrent func laid(turns: Int) async -> LaidPaper? {
        guard let picture = open(), let points = picture.cgImage else { return nil }
        let place = PaperCheck.corners(in: CIImage(cgImage: points))
        // One that goes on outside the picture is left as it is, so that nothing more of it is lost.
        let straight = place?.isWhole == false ? nil : PaperPicture.straight(picture, place)
        let corners = straight == nil ? [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)] : place!.all
        let whole = PaperPicture.turned(straight ?? picture, turns)
        return LaidPaper(whole: whole, seen: PaperPicture.small(whole), corners: (0..<4).map { corners[($0 - turns + 8) % 4] }, picture: points, place: place)
    }

    @concurrent func jpeg() async -> Data? { open().flatMap(PaperPicture.jpeg) }

    /// To look at on the page.
    @concurrent func small(_ longest: Double = 1600) async -> UIImage? {
        if case .page(let file, let number) = self { return PaperPicture.pages(of: file, only: [number], longest: longest).first }
        return open().map { PaperPicture.small($0, longest) }
    }

    /// Everything in some files, a page at a time. They are copied first: what one has been lent from another app can only be read now.
    @concurrent static func all(in files: [URL]) async -> [PaperSource] {
        var found: [PaperSource] = []
        for file in files {
            let isLent = file.startAccessingSecurityScopedResource()
            defer { if isLent { file.stopAccessingSecurityScopedResource() } }
            // Waits for a file that has to be fetched from iCloud.
            var data: Data?
            NSFileCoordinator().coordinate(readingItemAt: file, options: .withoutChanges, error: nil) { data = try? Data(contentsOf: $0) }
            guard let data else { continue }
            guard data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil else {
                found.append(.data(data))
                continue
            }
            guard let copy = try? Passing.papers.place().appending(path: "ritning.pdf"), (try? data.write(to: copy)) != nil else { continue }
            found += PaperPicture.numbers(of: copy).map { .page(copy, $0) }
        }
        return found
    }
}

/// An old drawing on the table, laid out straight.
nonisolated struct LaidPaper: Sendable {
    /// All of it, to be sent, and as large as the screen needs.
    var whole: UIImage, seen: UIImage
    /// Where its corners were in the picture, from its own top left and round.
    var corners: [CGPoint]
    /// The picture as it was taken, and where the paper lay in it.
    let picture: CGImage, place: PaperCorners?

    struct Verdict: Sendable {
        var faults: [PaperFault]
        /// The same paper turned, when its words said another way up than the phone did.
        var upright: (whole: UIImage, seen: UIImage)?
    }

    /// What the phone has against it, and which way it is read. Both at the same time, for somebody stands there and waits.
    @concurrent func judged() async -> Verdict {
        async let found = PaperCheck.look(at: picture, place)
        let turns = whole.cgImage.flatMap { PaperCheck.turns(of: CIImage(cgImage: $0)) } ?? 0
        let upright = turns == 0 ? nil : PaperPicture.turned(whole, turns)
        return Verdict(faults: await found.faults, upright: upright.map { ($0, PaperPicture.small($0)) })
    }
}

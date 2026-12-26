import RoomPlan
import SwiftUI

/// What the full screen opens with: the camera, or a scan that lies on the phone.
enum Scanning: Identifiable {
    case new
    case kept(Outbox.Waiting)

    var id: String { if case .kept(let scan) = self { scan.file } else { "new" } }
}

/// From the first wall to a plan at the office: the scan itself, and the sheet it becomes.
struct ScanFlow: View {
    let sync: Sync
    let finder: AddressFinder

    private enum Phase {
        case scanning
        case finished(HouseInHand)
        /// On the way to another floor of the same home, or to more of the same floor.
        case going(HouseInHand, toRoom: Bool)
        /// The room is scanned, but there was no room for it on the phone.
        case unsaved(CapturedRoom)
        case failed(ScanEnd)
    }

    private enum Question { case leave, next }

    @State private var phase: Phase
    @State private var stopRequested = false
    /// It has worked on the scan for so long that one must be able to give up.
    @State private var isSlow = false
    /// What has been found so far, and why it ended if nobody pressed "Klar".
    @State private var walk: ScanWalk
    /// A new scan is a new camera view.
    @State private var round = 0
    /// What is scanned now is more of a home that lies on the phone already. One comes back to it whatever happens here.
    @State private var next: HouseInHand.Next?

    @State private var address: String
    /// Written by the person, or said to be right by being sent.
    @State private var isOwnAddress: Bool
    /// The home is being scanned now, or has just been: what the phone thinks of the address is about this one.
    @State private var isHere: Bool
    @State private var isKeeping = false
    @State private var isReleasing = false
    @State private var isThrown = false
    @State private var trouble: String?

    @State private var isEditingAddress = false
    @State private var isSigningIn = false
    @State private var question: Question?
    @State private var isCameraOff = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(sync: Sync, finder: AddressFinder, start: Scanning = .new) {
        (self.sync, self.finder) = (sync, finder)
        guard case .kept(let scan) = start else {
            (_phase, _walk) = (State(initialValue: .scanning), State(initialValue: ScanWalk()))
            (_address, _isOwnAddress, _isHere) = (State(initialValue: ""), State(initialValue: false), State(initialValue: true))
            return
        }
        (_phase, _walk) = (State(initialValue: .finished(HouseInHand(scan, sync: sync))), State(initialValue: ScanWalk()))
        (_address, _isOwnAddress, _isHere) = (State(initialValue: scan.name ?? ""), State(initialValue: true), State(initialValue: false))
    }

    var body: some View {
        ZStack {
            RitbyGround()
            switch phase {
            case .scanning:
                camera
            case .finished(let house):
                NavigationStack {
                    if let joining = house.joining {
                        JoinView(house: house, joining: joining)
                            .background { RitbyGround() }
                            .toolbar { close(house.keepApart) }
                    } else {
                        result(house)
                    }
                }
            case .going(let house, let toRoom):
                NavigationStack {
                    Group {
                        if toRoom {
                            RitbyMessage(
                                title: "Ett rum till", message: "Börja i ett rum som redan är med. Gå sedan vidare till det nya.", action: "Fortsätt skanna"
                            ) { if let next = house.nextRoom() { scanMore(next) } }
                        } else {
                            NextFloorView(house: house, onStart: scanMore)
                        }
                    }
                    .background { RitbyGround() }
                    .toolbar { close { phase = .finished(house) } }
                }
            case .unsaved(let room):
                message(
                    "Telefonen är full", "Bostaden är skannad men inte sparad än. Stäng inte Ritby. Frigör lite plats i telefonen och kom tillbaka hit, så sparas den.",
                    action: "Spara nu"
                ) { keep(room) }
                // Back from where the room was made.
                .onChange(of: scenePhase) { if scenePhase == .active { keep(room) } }
            case .failed(let why):
                message(why.page.title, why.page.words, action: "Skanna igen", onAction: scanAgain)
            }
        }
        .preferredColorScheme(.dark)
        .tint(Color.ritbyInk)
        .sheet(isPresented: $isEditingAddress) {
            AddressView(address: address, near: finder.place) { written in
                address = written
                isOwnAddress = true
            }
        }
        .sheet(isPresented: $isSigningIn) { SignInView(sync: sync, sendsAfter: true) }
        .confirmationDialog(
            isScanning ? "Vill du avbryta skanningen?" : isUnsaved ? "Skanningen är inte sparad"
                : mayHaveArrived ? "Skanningen kan ha kommit fram" : "Skanningen är inte skickad",
            isPresented: Binding { question != nil } set: { if !$0 { question = nil } }, titleVisibility: .visible, presenting: question
        ) { question in
            if isScanning {
                // Only when it has worked on the scan for long.
                if stopRequested, walk.hasPlan { Button("Behåll det som är skannat") { finish(.failure(CancellationError())) } }
                Button("Avbryt skanningen", role: .destructive, action: goBack)
                Button(stopRequested ? "Vänta" : "Fortsätt skanna", role: .cancel) {}
            } else {
                if !isUnsaved { Button("Spara till senare") { goOn(after: question) } }
                Button("Släng skanningen", role: .destructive) {
                    throwAway()
                    if isUnsaved { goBack() } else { goOn(after: question) }
                }
                Button("Avbryt", role: .cancel) {}
            }
        } message: { _ in
            if isUnsaved { Text("Stänger du nu är den borta.") } else if !isScanning { Text("Sparar du den ligger den kvar under Skanningar.") }
            else if next != nil { Text("Det du har skannat innan är kvar.") }
        }
        .cameraIsOff($isCameraOff)
        // The address may come a moment after the scan is done.
        .onChange(of: finder.suggestion, initial: true) {
            if isHere, !isOwnAddress, !sending.isOnItsWay { address = finder.suggestion ?? "" }
        }
        // What stands on the sheet is what is kept, should the app be closed now.
        .onChange(of: address) {
            walk.draft.name = name
            writeAddress()
        }
    }

    private var isScanning: Bool { if case .scanning = phase { true } else { false } }
    private var mayHaveArrived: Bool { waiting.contains(where: \.mayHaveArrived) }
    /// What the queue has of the home that is shown.
    private var waiting: [Outbox.Waiting] {
        guard case .finished(let house) = phase else { return [] }
        return sync.queue.filter { scan in house.floors.contains { $0.file == scan.file } }
    }
    private var isUnsaved: Bool { if case .unsaved = phase { true } else { false } }

    private var camera: some View {
        ZStack(alignment: .bottom) {
            RoomCaptureScreen(
                stopRequested: stopRequested, showsModel: !LivePlan.isOn, onProgress: walk.saw, onSession: walk.feed.begin, onFinish: finish, onEndedEarly: walk.ended
            )
                .ignoresSafeArea()
                .id(round)
            Button(stopRequested ? "Bearbetar…" : "Klar") {
                stopRequested = true
            }
            .buttonStyle(RitbyButton(isSmall: true))
            .disabled(stopRequested)
            .padding(.bottom, 32)
        }
        .overlay(alignment: .topLeading) {
            Button("Avbryt", systemImage: "xmark") { question = .leave }
                .buttonStyle(RoundOnCamera())
                .opacity(stopRequested && !isSlow ? 0 : 1)
                .padding(.leading, 16)
        }
        .overlay(alignment: .topTrailing) {
            HomeLampButton(isOver: stopRequested)
                .buttonStyle(RoundOnCamera())
                .padding(.trailing, 16)
                .id(round)
        }
        .overlay { if LivePlan.isOn { LivePlanPaper(feed: walk.feed, isOver: stopRequested).id(round) } }
        .overlay(alignment: .bottomLeading) {
            SaysInTime(area: { [walk] in walk.area }, isOver: stopRequested)
                .padding(EdgeInsets(top: 0, leading: 16, bottom: 102, trailing: 150))
                .id(round)
        }
        .modifier(EndsWhenLeft(walk: walk, stopRequested: $stopRequested))
        // A home takes longer to walk through than the phone waits before it goes dark.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .task(id: stopRequested) {
            guard stopRequested, (try? await Task.sleep(for: .seconds(20))) != nil else { return }
            isSlow = true
        }
    }

    private func message(_ title: String, _ words: String, action: String, onAction: @escaping () -> Void) -> some View {
        NavigationStack {
            RitbyMessage(title: title, message: words, action: action, onAction: onAction)
                .background { RitbyGround() }
                .toolbar { close { if isUnsaved { question = .leave } else { goBack() } } }
        }
    }

    private func result(_ house: HouseInHand) -> some View {
        ResultView(
            house: house,
            isOpen: !isEditingAddress && !isSigningIn && question == nil,
            office: sync.office,
            address: address,
            isGuess: !isOwnAddress && sending == .ready && !address.isEmpty,
            sending: sending,
            onEditAddress: { isEditingAddress = true },
            onSend: { send(house) },
            onNextFloor: { withCamera { phase = .going(house, toRoom: false) } },
            onNextRoom: { withCamera { phase = .going(house, toRoom: true) } },
            onSignIn: { isSigningIn = true },
            onNewScan: scanAgain
        )
        .background { RitbyGround() }
        .toolbar {
            close { ask(.leave) }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !sending.isOnItsWay, let floor = house.inFront { SheetUndo(steps: Bindable(floor).steps) }
                Menu("Mer", systemImage: "ellipsis") {
                    if !sending.isOnItsWay, house.floors.count == 1, let other = house.otherWay {
                        Button(other.words, systemImage: "square.stack") { Task { await house.divide(other.cut) } }
                    }
                    if let files = house.inFront?.shared, !files.isEmpty { ShareLink(items: files) { Label("Dela som fil", systemImage: "square.and.arrow.up") } }
                    Link(destination: sync.scansPage) { Label("Öppna Skannare på webben", systemImage: "safari") }
                }
            }
        }
        .toolbarBackground(.hidden, for: .navigationBar)
    }

    private func close(_ action: @escaping () -> Void) -> some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Stäng", systemImage: "xmark", action: action)
        }
    }

    private var sending: ResultView.Sending {
        guard case .finished = phase, !isThrown else { return .ready }
        // Several floors are on their way until the last of them is there.
        let waiting = waiting
        if waiting.isEmpty { return .sent }
        if isReleasing { return .sending }
        if let trouble { return .failed(trouble) }
        if let why = waiting.lazy.compactMap(\.refusal).first { return .failed(why) }
        if waiting.contains(where: \.isKept) { return .ready }
        if sync.login == nil { return .needsLogin }
        return sync.message.map { .waits($0) } ?? .sending
    }

    /// The camera first: with it switched off nothing on the page is given up for a scan that cannot be made.
    private func withCamera(_ go: @escaping () -> Void) {
        Task { if await Camera.isAllowed() { go() } else { isCameraOff = true } }
    }

    private func scanAgain() {
        withCamera {
            switch phase {
            case .finished: ask(.next)
            case .failed: if let next { scanMore(next) } else { startOver() }
            case .scanning, .unsaved, .going: break
            }
        }
    }

    /// What nobody has sent is asked about. The rest goes by itself, whatever one does here.
    private func ask(_ next: Question) {
        if sending.isOnItsWay { goOn(after: next) } else { question = next }
    }

    private func goOn(after question: Question) {
        switch question {
        case .leave: leave()
        case .next: startOver()
        }
    }

    private func leave() {
        finder.end()
        // Away because somebody said so, or safe already.
        Task { [walk] in await walk.finish() }
        dismiss()
    }

    /// From a scan that came to nothing: to the floors that are there already, if there are any.
    private func goBack() {
        guard let house = next?.house else { return leave() }
        Task { [walk] in await walk.finish() }
        (phase, next) = (.finished(house), nil)
    }

    private func throwAway() {
        guard case .finished(let house) = phase else { return }
        isThrown = true
        Task { await house.throwAway() }
    }

    private func startOver() {
        begin()
        (address, isOwnAddress, isHere) = ("", false, true)
        Task { await finder.begin() }
    }

    private func scanMore(_ more: HouseInHand.Next) {
        begin()
        next = more
        (walk.draft.name, walk.draft.beside) = (name, more.beside)
    }

    private func begin() {
        (stopRequested, isSlow, walk, next, isThrown, trouble) = (false, false, ScanWalk(), nil, false, nil)
        round += 1
        phase = .scanning
    }

    private func finish(_ result: Result<CapturedRoom, any Error>) {
        guard isScanning else { return }
        finder.end()
        if let room = walk.best(of: result) {
            keep(room)
        } else {
            Task { [walk] in await walk.finish() }
            phase = .failed(walk.end ?? .noWalls)
        }
    }

    /// Before it is shown, and before anybody has decided anything: a phone call must not take away a walk round a whole home.
    private func keep(_ room: CapturedRoom) {
        guard !isKeeping else { return }
        isKeeping = true
        let house = next?.house ?? HouseInHand(sync: sync)
        house.address = name
        Task {
            do {
                try await house.add(room, next?.goal, end: walk.end)
                await walk.finish()
                (phase, next) = (.finished(house), nil)
                // The address may have come while it was being written.
                writeAddress()
            } catch {
                phase = .unsaved(room)
            }
            isKeeping = false
        }
    }

    private var name: String? {
        let name = address.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    private func writeAddress() {
        guard case .finished(let house) = phase, !isThrown else { return }
        house.address = name
    }

    private func send(_ house: HouseInHand) {
        guard !isReleasing else { return }
        (isReleasing, trouble) = (true, nil)
        Task {
            do {
                try await house.send()
                // It goes by itself as soon as somebody has signed in, now or later.
                if sync.login == nil { isSigningIn = true }
            } catch {
                trouble = "Skanningen gick inte att skicka. Den ligger kvar i telefonen."
            }
            isReleasing = false
        }
    }
}

/// A small round button on the camera's picture.
private struct RoundOnCamera: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let face = configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        if #available(iOS 26, *) {
            face.glassEffect(.regular.interactive(), in: .circle)
        } else {
            face
                .background(.ultraThinMaterial, in: Circle())
                .opacity(configuration.isPressed ? 0.7 : 1)
        }
    }
}

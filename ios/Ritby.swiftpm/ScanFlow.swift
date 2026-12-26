import RoomPlan
import SwiftUI

/// What the full screen opens with: the camera, or a scan that was finished and never saved.
enum Scanning: Identifiable {
    case new
    case kept(Outbox.Waiting)

    var id: String { if case .kept(let scan) = self { scan.file } else { "new" } }
}

/// From the first wall to a saved plan: the scan itself, and the sheet it becomes.
struct ScanFlow: View {
    let sync: Sync
    let finder: AddressFinder
    /// A scan that has come here from another phone is shown and saved also where no new one can be made.
    let canScan: Bool
    /// It is saved, and on its way from this page to its place among the plans.
    let onSaved: (Landing.Paper) -> Void

    private enum Phase {
        case scanning
        case finished(Finished)
        /// The room is scanned, but there was no room for it on the phone.
        case unsaved(CapturedRoom)
        case failed(String)
    }

    /// It is on the phone's disk from the moment it is shown.
    private struct Finished {
        /// What the queue calls it.
        var file: String
        var home: HomeModel
        /// To share by hand.
        var files: [URL]
    }

    private enum Question { case leave, again }

    @State private var phase: Phase
    @State private var stopRequested = false
    /// It has worked on the scan for so long that one must be able to give up.
    @State private var isSlow = false
    /// Set when the scan ended on RoomPlan's size limit, so the result says it is partial.
    @State private var limitReached: Bool
    /// A new scan is a new camera view.
    @State private var round = 0

    @State private var address: String
    /// Written by the person.
    @State private var isOwnAddress: Bool
    /// The home is being scanned now, or has just been: what the phone thinks of the address is about this one.
    @State private var isHere: Bool
    @State private var isKeeping = false
    /// Pressed "Spara", or thrown away. From then on nothing more is written about it here.
    @State private var isDecided = false
    @State private var trouble: String?

    @State private var isEditingAddress = false
    @State private var question: Question?
    @State private var isCameraOff = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(sync: Sync, finder: AddressFinder, start: Scanning = .new, canScan: Bool = true, onSaved: @escaping (Landing.Paper) -> Void) {
        (self.sync, self.finder, self.canScan, self.onSaved) = (sync, finder, canScan, onSaved)
        guard case .kept(let scan) = start else {
            (_phase, _limitReached) = (State(initialValue: .scanning), State(initialValue: false))
            (_address, _isOwnAddress, _isHere) = (State(initialValue: ""), State(initialValue: false), State(initialValue: true))
            return
        }
        _phase = State(initialValue: .finished(Finished(file: scan.file, home: .of(scan), files: Self.toShare(scan.scan))))
        _limitReached = State(initialValue: scan.isPartial)
        (_address, _isOwnAddress, _isHere) = (State(initialValue: scan.name ?? ""), State(initialValue: true), State(initialValue: false))
    }

    var body: some View {
        ZStack {
            RitbyGround()
            switch phase {
            case .scanning:
                camera.transition(.opacity)
            case .finished(let scan):
                NavigationStack { result(scan) }.transition(.opacity)
            case .unsaved(let room):
                message(
                    "Telefonen är full", "Bostaden är skannad men inte sparad än. Stäng inte Ritby. Frigör lite plats i telefonen och kom tillbaka hit, så sparas den.",
                    action: "Spara nu"
                ) { keep(room) }
                // Back from where the room was made.
                .onChange(of: scenePhase) { if scenePhase == .active { keep(room) } }
            case .failed(let why):
                message("Skanningen misslyckades", why, action: "Försök igen", onAction: scanAgain)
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
        .confirmationDialog(
            isScanning ? "Vill du avbryta skanningen?" : isUnsaved ? "Skanningen är inte sparad"
                : question == .again ? "Vill du skanna om?" : "Vill du spara skanningen?",
            isPresented: Binding { question != nil } set: { if !$0 { question = nil } }, titleVisibility: .visible, presenting: question
        ) { question in
            if isScanning {
                Button("Avbryt skanningen", role: .destructive, action: leave)
                Button("Fortsätt skanna", role: .cancel) {}
            } else if question == .again {
                Button("Skanna om", role: .destructive) {
                    throwAway()
                    startOver()
                }
                Button("Avbryt", role: .cancel) {}
            } else {
                if case .finished(let scan) = phase { Button("Spara") { save(scan, from: nil) } }
                Button("Släng skanningen", role: .destructive) {
                    throwAway()
                    leave()
                }
                Button("Avbryt", role: .cancel) {}
            }
        } message: { question in
            if isUnsaved { Text("Stänger du nu är den borta.") } else if question == .again { Text("Den här skanningen slängs då.") }
        }
        .cameraIsOff($isCameraOff)
        // The address may come a moment after the scan is done.
        .onChange(of: finder.suggestion, initial: true) {
            if isHere, !isOwnAddress, !isDecided { address = finder.suggestion ?? "" }
        }
        // What stands on the sheet is what is kept, should the app be closed now.
        .onChange(of: address) { writeAddress() }
    }

    private var isScanning: Bool { if case .scanning = phase { true } else { false } }
    private var isUnsaved: Bool { if case .unsaved = phase { true } else { false } }

    private var camera: some View {
        ZStack(alignment: .bottom) {
            RoomCaptureScreen(stopRequested: stopRequested, onFinish: finish, onLimitReached: { limitReached = true })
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
                .toolbar { close { if isUnsaved { question = .leave } else { leave() } } }
        }
    }

    private func result(_ scan: Finished) -> some View {
        ResultView(
            home: scan.home,
            office: sync.office,
            address: address,
            isGuess: !isOwnAddress && !address.isEmpty,
            limitReached: limitReached,
            trouble: trouble,
            onEditAddress: { isEditingAddress = true },
            onSave: { save(scan, from: $0) },
            onScanAgain: canScan ? { scanAgain() } : nil
        )
        .background { RitbyGround() }
        .toolbar {
            close { question = .leave }
            if !scan.files.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Mer", systemImage: "ellipsis") {
                        ShareLink(items: scan.files) { Label("Dela skanningen som fil", systemImage: "square.and.arrow.up") }
                    }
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

    /// The camera first: with it switched off nothing on the page is given up for a scan that cannot be made.
    private func scanAgain() {
        Task {
            guard await Camera.isAllowed() else {
                isCameraOff = true
                return
            }
            switch phase {
            case .finished: question = .again
            case .failed: startOver()
            case .scanning, .unsaved: break
            }
        }
    }

    private func leave() {
        finder.end()
        dismiss()
    }

    private func throwAway() {
        guard case .finished(let scan) = phase else { return }
        isDecided = true
        Task { await sync.discard(scan.file) }
    }

    private func startOver() {
        (stopRequested, isSlow, limitReached, isDecided) = (false, false, false, false)
        round += 1
        phase = .scanning
        (address, isOwnAddress, isHere, trouble) = ("", false, true, nil)
        Task { await finder.begin() }
    }

    private func finish(_ result: Result<CapturedRoom, any Error>) {
        guard isScanning else { return }
        finder.end()
        switch result {
        case .success(let room): keep(room)
        case .failure(let error): phase = .failed(error.localizedDescription)
        }
    }

    /// Before it is shown, and before anybody has decided anything: a phone call must not take away a walk round a whole home.
    private func keep(_ room: CapturedRoom) {
        guard !isKeeping else { return }
        isKeeping = true
        Task {
            do {
                let scan = ScanPlan(capturedRoom: room)
                let file = try await sync.keep(scan: scan.jsonData(), roomPlan: try? JSONEncoder().encode(room), name: name, isPartial: limitReached)
                // Only for sharing by hand, so it is no matter if there is no room for them.
                let files = (try? ScanFiles(room: room)).map { [$0.plan, $0.roomPlan] } ?? Self.toShare(scan)
                let home = HomeModel(scan)
                // From the camera's picture to the dark table, where the home then stands.
                withAnimation(.easeInOut(duration: 0.35)) { phase = .finished(Finished(file: file, home: home, files: files)) }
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
        guard case .finished(let scan) = phase, !isDecided else { return }
        Task { try? await sync.name(scan.file, name) }
    }

    /// It is on the disk already. All that is left is to say that it is right.
    private func save(_ scan: Finished, from paper: CGRect?) {
        guard !isDecided else { return }
        (isDecided, trouble) = (true, nil)
        Task {
            do {
                try await sync.name(scan.file, name)
                try await sync.save(scan.file)
                finder.end()
                onSaved(Landing.Paper(id: scan.file, face: .plan(scan.home, address: name ?? "", office: sync.office), from: paper ?? .zero))
            } catch {
                (isDecided, trouble) = (false, "Det gick inte att spara. Försök igen.")
            }
        }
    }

    /// For a scan from another day, whose own files are gone.
    private static func toShare(_ scan: ScanPlan) -> [URL] {
        let file = FileManager.default.temporaryDirectory.appending(path: "skanning.json")
        do {
            try scan.jsonData().write(to: file)
            return [file]
        } catch {
            return []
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

import RoomPlan
import SwiftUI

/// From the first wall to a plan at the office: the scan itself, and the sheet it becomes.
struct ScanFlow: View {
    let sync: Sync
    let finder: AddressFinder

    private enum Phase {
        case scanning
        case finished(ScanFiles, HomeModel)
        case failed(String)
    }

    @State private var phase = Phase.scanning
    @State private var stopRequested = false
    /// Set when the scan ended on RoomPlan's size limit, so the result says it is partial.
    @State private var limitReached = false
    /// A new scan is a new camera view.
    @State private var round = 0

    @State private var address = ""
    /// Written by the person, or said to be right by being sent.
    @State private var isOwnAddress = false
    /// What the queue calls this scan, once it is in it: pressed again it is not sent twice.
    @State private var file: String?
    @State private var isAdding = false
    @State private var trouble: String?

    @State private var isEditingAddress = false
    @State private var isSigningIn = false
    @State private var asksToLeave = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            RitbyGround()
            switch phase {
            case .scanning:
                camera
            case .finished(let files, let home):
                NavigationStack { result(files, home) }
            case .failed(let message):
                NavigationStack {
                    RitbyMessage(title: "Skanningen misslyckades", message: message, action: "Försök igen", onAction: startOver)
                        .background { RitbyGround() }
                        .toolbar { close { dismiss() } }
                }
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
        .sheet(isPresented: $isSigningIn) {
            SignInView(sync: sync, sendsAfter: true) {
                if case .finished(let files, _) = phase, file == nil { send(files) }
            }
        }
        .confirmationDialog(
            isScanning ? "Vill du avbryta skanningen?" : "Skanningen är inte skickad",
            isPresented: $asksToLeave, titleVisibility: .visible
        ) {
            Button(isScanning ? "Avbryt skanningen" : "Släng skanningen", role: .destructive) {
                finder.end()
                dismiss()
            }
            Button(isScanning ? "Fortsätt skanna" : "Behåll den", role: .cancel) {}
        }
        // The address may come a moment after the scan is done.
        .onChange(of: finder.suggestion, initial: true) {
            if !isOwnAddress, file == nil { address = finder.suggestion ?? "" }
        }
    }

    private var isScanning: Bool { if case .scanning = phase { true } else { false } }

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
            Button("Avbryt", systemImage: "xmark") { asksToLeave = true }
                .buttonStyle(RoundOnCamera())
                .opacity(stopRequested ? 0 : 1)
                .padding(.leading, 16)
        }
    }

    private func result(_ files: ScanFiles, _ home: HomeModel) -> some View {
        ResultView(
            home: home,
            office: sync.office,
            address: $address,
            isGuess: !isOwnAddress && file == nil && !address.isEmpty,
            limitReached: limitReached,
            sending: sending,
            onEditAddress: { isEditingAddress = true },
            onSend: { send(files) },
            onSignIn: { isSigningIn = true },
            onNewScan: startOver
        )
        .background { RitbyGround() }
        .toolbar {
            close {
                if sending.isOnItsWay { dismiss() } else { asksToLeave = true }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Mer", systemImage: "ellipsis") {
                    ShareLink(items: [files.plan, files.roomPlan]) { Label("Dela som fil", systemImage: "square.and.arrow.up") }
                    Link(destination: sync.scansPage) { Label("Öppna Skannare på webben", systemImage: "safari") }
                }
            }
        }
        .toolbarBackground(.hidden, for: .navigationBar)
    }

    private func close(_ action: @escaping () -> Void) -> some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Stäng", systemImage: "xmark", action: action)
                .disabled(sending == .sending)
        }
    }

    private var sending: ResultView.Sending {
        if let trouble { return .failed(trouble) }
        guard let file else { return isAdding ? .sending : .ready }
        if let why = sync.refusal(of: file) { return .failed(why) }
        guard sync.pending.contains(file) else { return .sent }
        if sync.login == nil { return .needsLogin }
        return sync.message.map { .waits($0) } ?? .sending
    }

    private func startOver() {
        stopRequested = false
        limitReached = false
        (address, isOwnAddress, file, trouble) = ("", false, nil, nil)
        round += 1
        phase = .scanning
        Task { await finder.begin() }
    }

    private func finish(_ result: Result<CapturedRoom, any Error>) {
        finder.end()
        do {
            let files = try ScanFiles(room: result.get())
            phase = .finished(files, HomeModel(files.scan))
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func send(_ files: ScanFiles) {
        guard sync.login != nil else {
            isSigningIn = true
            return
        }
        guard !isAdding else { return }
        (isAdding, trouble) = (true, nil)
        Task {
            do {
                // The server said no to this scan, and says it again. It is taken out before it is tried anew.
                if let file { await sync.discard(file) }
                let name = address.trimmingCharacters(in: .whitespaces)
                file = try await sync.add(
                    scan: Data(contentsOf: files.plan), roomPlan: try? Data(contentsOf: files.roomPlan), name: name.isEmpty ? nil : name
                )
            } catch {
                trouble = "Skanningen gick inte att spara. Finns det plats kvar i telefonen?"
            }
            isAdding = false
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

import RoomPlan
import SwiftUI

/// The app's three places. The bar is the system's own, so it is Liquid Glass where the phone has that. The app always
/// starts on the first, and nothing is fetched there that the scan would have to wait for.
struct ContentView: View {
    private enum Place { case scan, plans, account }

    @State private var workspace: Workspace
    @State private var place = Place.scan
    @State private var finder = AddressFinder()
    @State private var scanning: Scanning?
    @State private var redrawing: Redrawing?
    @State private var webPlace: WebPlace?
    @State private var isCameraOff = false
    @State private var isSigningIn = false
    /// What was asked for when it turned out that nobody was signed in.
    @State private var afterSignIn: Redrawing?
    @State private var isClosed = false
    @Environment(\.scenePhase) private var scenePhase

    init(workspace: Workspace) { _workspace = State(initialValue: workspace) }

    private var sync: Sync { workspace.sync }

    var body: some View {
        TabView(selection: $place) {
            Group {
                if RoomCaptureSession.isSupported {
                    StartView(
                        workspace: workspace, onStart: start, onRedraw: { redraw(.new) }, onSignIn: { isSigningIn = true },
                        onOpenScan: { scanning = .kept($0) }, onOpenRedraw: { redraw(.kept($0)) }
                    )
                } else {
                    // Without the sensor the phone can still do the other half of what Ritby does.
                    RitbyMessage(
                        title: "LiDAR saknas", message: "Skanningen kräver en iPhone Pro med LiDAR-sensor.",
                        action: workspace.access.isClosed ? nil : "Fota en gammal ritning", onAction: { redraw(.new) }
                    )
                }
            }
            .background { RitbyGround() }
            .tabItem { Label("Skanna", systemImage: "viewfinder") }
            .tag(Place.scan)

            PlansView(
                workspace: workspace, onSignIn: { isSigningIn = true }, onStart: start, onOpenRedraw: { redraw(.kept($0)) },
                onOpenWeb: { webPlace = $0 }
            )
            .tabItem { Label("Planritningar", systemImage: "square.stack") }
            .badge(workspace.redraws.asking)
            .tag(Place.plans)

            AccountView(workspace: workspace, onSignIn: { isSigningIn = true }, onOpenWeb: { webPlace = $0 })
                .tabItem { Label("Konto", systemImage: "person.crop.circle") }
                .tag(Place.account)
        }
        .modifier(BarGoesAside())
        .tint(Color.ritbySignal)
        .overlay { LandingLayer(landing: workspace.landing) }
        .sensoryFeedback(Feel.starts, trigger: scanning != nil) { _, isScanning in isScanning }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $isSigningIn, onDismiss: goOnAfterSignIn) { SignInView(sync: sync) }
        .fullScreenCover(item: $scanning) { ScanFlow(sync: sync, finder: finder, start: $0, onSaved: putInPlace) }
        .fullScreenCover(item: $redrawing) { RedrawFlow(workspace: workspace, start: $0, onApproved: putInPlace) }
        .fullScreenCover(item: $webPlace, onDismiss: { Task { await workspace.library.refresh() } }) { WebPageView(workspace: workspace, place: $0) }
        .cameraIsOff($isCameraOff)
        .alert(WebAccess.closedWords, isPresented: $isClosed) { Button("OK") {} }
        // Old drawings that were being drawn when the app was left.
        .onChange(of: scenePhase, initial: true) { if scenePhase == .active { workspace.redraws.goOn() } }
        .task(id: "\(scenePhase) \(sync.login == nil)") { if scenePhase == .active { await workspace.logo.refresh() } }
        // The web has just answered, so the network is back.
        .onChange(of: sync.inStep) { if sync.inStep != nil { workspace.redraws.goOn() } }
        .onChange(of: sync.scans) { workspace.library.hearScans() }
        .onChange(of: sync.queue, initial: true) { workspace.library.hearScans() }
        .onChange(of: sync.login == nil) { _, isOut in
            guard isOut else { return }
            workspace.library.forget()
            workspace.logo.forget()
            WebPageView.forget()
        }
        // Outermost, so that the pages over the tabs have it too.
        .environment(\.officeLogo, workspace.logo.faces)
    }

    private func start() {
        guard RoomCaptureSession.isSupported, scanning == nil else { return }
        Task {
            // The first time the phone asks whether it may know where it is, and only then does the camera open.
            await finder.begin()
            guard await Camera.isAllowed() else {
                finder.end()
                isCameraOff = true
                return
            }
            scanning = .new
        }
    }

    /// The office pays for the plan, so somebody has to be signed in before a drawing is photographed.
    private func redraw(_ start: Redrawing) {
        if case .new = start {
            if sync.login == nil {
                (afterSignIn, isSigningIn) = (start, true)
                return
            }
            if workspace.access.isClosed {
                isClosed = true
                return
            }
        }
        redrawing = start
    }

    private func goOnAfterSignIn() {
        // There is nothing more to do under Konto. Whoever has signed in there is about to scan.
        if sync.login != nil, place == .account { place = .scan }
        guard let wanted = afterSignIn else { return }
        afterSignIn = nil
        if sync.login != nil { redraw(wanted) }
    }

    /// Saved or approved. The page over the tabs is gone in the same moment as its paper lies over the plans, and flies to its place.
    private func putInPlace(_ paper: Landing.Paper) {
        place = .plans
        if paper.from.isEmpty {
            (scanning, redrawing) = (nil, nil)
            return
        }
        workspace.landing.send(paper)
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { (scanning, redrawing) = (nil, nil) }
    }
}

/// The bar makes itself small while one scrolls down a long list.
private struct BarGoesAside: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content
        }
    }
}

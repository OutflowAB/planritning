import RoomPlan
import SwiftUI

/// The app's three places. The bar is the system's own, so it is Liquid Glass where the phone has that.
struct ContentView: View {
    let sync: Sync

    private enum Place { case scan, scans, account }

    @State private var place = Place.scan
    @State private var finder = AddressFinder()
    @State private var scanning: Scanning?
    @State private var isCameraOff = false
    @State private var isSigningIn = false

    var body: some View {
        TabView(selection: $place) {
            Group {
                if RoomCaptureSession.isSupported {
                    StartView(sync: sync, onStart: start, onSignIn: { isSigningIn = true }, onShowWaiting: { place = .scans })
                } else {
                    RitbyMessage(title: "LiDAR saknas", message: "Skanningen kräver en iPhone Pro med LiDAR-sensor.")
                }
            }
            .background { RitbyGround() }
            .tabItem { Label("Skanna", systemImage: "viewfinder") }
            .tag(Place.scan)

            ScansView(sync: sync, onSignIn: { isSigningIn = true }, onStart: start, onOpen: { scanning = .kept($0) })
                .tabItem { Label("Skanningar", systemImage: "square.stack") }
                .badge(sync.queue.count)
                .tag(Place.scans)

            AccountView(sync: sync, onSignIn: { isSigningIn = true })
                .tabItem { Label("Konto", systemImage: "person.crop.circle") }
                .tag(Place.account)
        }
        .modifier(BarGoesAside())
        .tint(Color.ritbySignal)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $isSigningIn) { SignInView(sync: sync) }
        .fullScreenCover(item: $scanning) { ScanFlow(sync: sync, finder: finder, start: $0) }
        .cameraIsOff($isCameraOff)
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

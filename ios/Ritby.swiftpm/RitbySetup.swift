import AVFoundation
import Network
import SwiftUI
import UIKit

extension AboutPhone {
    /// Since iOS 16 the name is just "iPhone". The office names the phone when it is connected.
    static var thisOne: AboutPhone {
        AboutPhone(
            name: UIDevice.current.name,
            model: modelName ?? UIDevice.current.model,
            systemVersion: UIDevice.current.systemVersion,
            appVersion: appVersion
        )
    }

    static var appVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    /// The phones that have LiDAR, as people call them. A later one is just "iPhone" until it is written here.
    private static var modelName: String? {
        var system = utsname()
        uname(&system)
        let machine = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return [
            "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
            "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
            "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
            "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max",
            "iPhone18,1": "iPhone 17 Pro", "iPhone18,2": "iPhone 17 Pro Max",
        ][machine]
    }
}

/// Around the app's first view: sends when the app comes to the front and when the network is back.
struct KeepsInSync: ViewModifier {
    let sync: Sync
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { sync.sendNow() }
            }
            .task {
                for await path in NWPathMonitor() where path.status == .satisfied { sync.sendNow() }
            }
    }
}

enum Camera {
    /// Asks the first time. After a no only the phone's own settings can change it.
    static func isAllowed() async -> Bool { await AVCaptureDevice.requestAccess(for: .video) }
}

extension Sync {
    static func onThisPhone() -> Sync {
        let sync = Sync(outbox: Outbox(), about: .thisOne)
        sync.onSending = TimeToFinish().hold
        return sync
    }
}

extension Workspace {
    static func onThisPhone() -> Workspace {
        let workspace = Workspace(sync: .onThisPhone())
        workspace.redraws.onWorking = TimeToFinish(called: "Rita om ritningar").hold
        return workspace
    }
}

extension View {
    func cameraIsOff(_ isShown: Binding<Bool>) -> some View {
        alert("Kameran är avstängd för Ritby", isPresented: isShown) {
            Button("Öppna Inställningar") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
            Button("Avbryt", role: .cancel) {}
        } message: {
            Text("Slå på den i Inställningar, så går det att skanna.")
        }
    }
}

/// Lets a scan reach the office although the phone has been put away. iOS gives about half a minute.
final class TimeToFinish {
    private let name: String
    private var task = UIBackgroundTaskIdentifier.invalid

    init(called name: String = "Skicka skanningar") { self.name = name }

    func hold(_ isSending: Bool) {
        end()
        guard isSending else { return }
        task = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.end() }
    }

    private func end() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}

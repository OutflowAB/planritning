import AVFoundation
import Network
import RoomPlan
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

    /// The phones as people call them. A later one is just "iPhone" until it is written here.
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
            // Without LiDAR.
            "iPhone11,8": "iPhone XR", "iPhone11,2": "iPhone XS", "iPhone11,4": "iPhone XS Max", "iPhone11,6": "iPhone XS Max",
            "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max", "iPhone12,8": "iPhone SE",
            "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13",
            "iPhone14,6": "iPhone SE", "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus", "iPhone15,4": "iPhone 15",
            "iPhone15,5": "iPhone 15 Plus", "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus", "iPhone17,5": "iPhone 16e",
            "iPhone18,3": "iPhone 17", "iPhone18,4": "iPhone Air",
        ][machine]
    }
}

/// Around the app's first view: sends when the app comes to the front and when the network is back.
struct KeepsInSync: ViewModifier {
    let workspace: Workspace
    private var sync: Sync { workspace.sync }
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { sync.sendNow() }
            }
            .task {
                for await path in NWPathMonitor() where path.status == .satisfied {
                    sync.sendNow()
                    workspace.redraws.goOn()
                }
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
        // What was left of a scan if the app was closed in the middle of it.
        Task { await sync.keepLeftOvers() }
        return sync
    }
}

extension Workspace {
    static func onThisPhone() -> Workspace {
        // From the last time the app was open.
        Passing.clearAll()
        // The only place where the phone is asked.
        let workspace = Workspace(sync: .onThisPhone(), canScan: RoomCaptureSession.isSupported)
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

/// Lets a scan reach the disk or the office although the phone has been put away. iOS gives about half a minute.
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

import AVFoundation
import Observation
import SwiftUI

/// The phone's lamp during a scan, for cellars and wardrobes. RoomPlan wants at least 50 lux (WWDC22 session 10127). It belongs to
/// the same camera that RoomPlan looks through, and iOS may put it out by itself: `isTorchAvailable` turns false "if, for example,
/// the device overheats and needs to cool off" (AVCaptureDevice.h).
@Observable
final class HomeLamp {
    private(set) var isLit = false
    /// No button is shown without it.
    private(set) var canBeLit = false

    /// A part of all the light it has. `maxAvailableTorchLevel` is as much as iOS allows just now, which is less on a warm phone.
    static let strength = AVCaptureDevice.maxAvailableTorchLevel

    @ObservationIgnored private let camera: AVCaptureDevice?
    @ObservationIgnored private var follows: [NSKeyValueObservation] = []

    init() {
        let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        self.camera = camera?.hasTorch == true && camera?.isTorchModeSupported(.on) == true ? camera : nil
    }

    /// When the camera's picture comes up.
    func begin() {
        guard let camera, follows.isEmpty else { return }
        // They may come on any thread.
        follows = [
            camera.observe(\.isTorchAvailable) { [weak self] _, _ in Task { @MainActor in self?.look() } },
            camera.observe(\.isTorchActive) { [weak self] _, _ in Task { @MainActor in self?.look() } },
        ]
        look()
    }

    func press() { set(!isLit) }

    /// When the scan ends, however it ends.
    func end() {
        follows = []
        if isLit { set(false) }
        canBeLit = false
    }

    private func set(_ isOn: Bool) {
        guard let camera, (try? camera.lockForConfiguration()) != nil else { return }
        defer { camera.unlockForConfiguration() }
        if isOn {
            // Too warm: it stays dark, and the button goes away by itself.
            guard camera.isTorchAvailable, (try? camera.setTorchModeOn(level: Self.strength)) != nil else { return look() }
        } else {
            camera.torchMode = .off
        }
        isLit = isOn
    }

    private func look() {
        guard let camera, !follows.isEmpty else { return }
        (canBeLit, isLit) = (camera.isTorchAvailable, camera.isTorchActive)
    }
}

/// On the camera's picture, in the same style as the button that closes it. Nothing at all where there is no lamp to light.
struct HomeLampButton: View {
    /// Pressed "Klar". A lamp that is not needed only warms the phone.
    let isOver: Bool
    @State private var lamp = HomeLamp()

    var body: some View {
        ZStack {
            if lamp.canBeLit {
                Button("Lampa", systemImage: lamp.isLit ? "flashlight.on.fill" : "flashlight.off.fill", action: lamp.press)
                    .contentTransition(.symbolEffect(.replace))
                    .sensoryFeedback(.selection, trigger: lamp.isLit)
                    .accessibilityAddTraits(.isToggle)
                    .accessibilityValue(lamp.isLit ? "På" : "Av")
            }
        }
        .onAppear(perform: lamp.begin)
        .onDisappear(perform: lamp.end)
        .onChange(of: isOver) { if isOver { lamp.end() } }
    }
}

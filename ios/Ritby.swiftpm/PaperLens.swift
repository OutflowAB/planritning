import AVFoundation
import SwiftUI

/// The camera's picture of the table, and what the phone sees in it. Nothing is kept until the shutter has been pressed.
struct PaperLens: UIViewRepresentable {
    /// How many times the shutter has been pressed.
    let presses: Int
    /// A few times a second.
    let onSees: (PaperGlance) -> Void
    /// As it is seen on the screen, and how many quarters it is to be turned clockwise to stand as the phone was held. Nil when the camera
    /// gave no picture.
    let onTook: (UIImage?, Int) -> Void

    static var exists: Bool { Camera.back != nil }

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        view.isAccessibilityElement = false
        view.layer.session = context.coordinator.session
        view.layer.videoGravity = .resizeAspect
        context.coordinator.start()
        return view
    }

    func updateUIView(_ view: Preview, context: Context) {
        let camera = context.coordinator
        (camera.onSees, camera.onTook) = (onSees, onTook)
        guard presses > camera.presses else { return }
        camera.presses = presses
        // It stands still from the press until the paper is lifted out of it.
        view.layer.connection?.isEnabled = false
        camera.take { [weak view] in view?.layer.connection?.isEnabled = true }
    }

    static func dismantleUIView(_ view: Preview, coordinator: Coordinator) { coordinator.stop() }
    func makeCoordinator() -> Coordinator { Coordinator(onSees: onSees, onTook: onTook) }

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        override var layer: AVCaptureVideoPreviewLayer { super.layer as! AVCaptureVideoPreviewLayer }
    }

    final class Coordinator {
        var onSees: (PaperGlance) -> Void
        var onTook: (UIImage?, Int) -> Void
        var presses = 0
        private var camera: Camera!
        var session: AVCaptureSession { camera.session }

        init(onSees: @escaping (PaperGlance) -> Void, onTook: @escaping (UIImage?, Int) -> Void) {
            (self.onSees, self.onTook) = (onSees, onTook)
            camera = Camera { [weak self] seen in Task { @MainActor in self?.onSees(seen) } }
        }

        func start() { camera.start() }
        func stop() { camera.stop() }
        /// `onNothing` when there was no picture, so that one may press again.
        func take(_ onNothing: @escaping @MainActor () -> Void) {
            camera.take { [weak self] picture, turns in
                Task { @MainActor in
                    if picture == nil { onNothing() }
                    self?.onTook(picture, turns)
                }
            }
        }
    }

    /// Everything that the system wants done on another thread than the page's. Only `queue` touches what is in here.
    nonisolated final class Camera: NSObject, @unchecked Sendable {
        let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "Fota en ritning")
        private let photos = AVCapturePhotoOutput()
        private let frames = AVCaptureVideoDataOutput()
        private let onSees: @Sendable (PaperGlance) -> Void
        private var isBuilt = false
        private var onPhoto: (@Sendable (UIImage?, Int) -> Void)?
        /// Knows how the phone is held, although the page never turns.
        private var level: AVCaptureDevice.RotationCoordinator?
        private var turns = 0
        private var lastLook = 0.0

        /// The one with all the lenses comes first: held near a small drawing, the phone then changes to the lens that can see it sharp.
        static var back: AVCaptureDevice? {
            AVCaptureDevice.DiscoverySession(
                deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera], mediaType: .video, position: .back
            ).devices.first
        }

        init(onSees: @escaping @Sendable (PaperGlance) -> Void) {
            self.onSees = onSees
            super.init()
            // After a phone call the system goes on by itself, but not when something in the camera has stopped.
            NotificationCenter.default.addObserver(self, selector: #selector(start), name: AVCaptureSession.runtimeErrorNotification, object: session)
        }

        @objc func start() {
            queue.async { [self] in
                if !isBuilt { build() }
                guard isBuilt, !session.isRunning else { return }
                session.startRunning()
            }
        }

        func stop() {
            queue.async { [self] in if session.isRunning { session.stopRunning() } }
        }

        func take(_ done: @escaping @Sendable (UIImage?, Int) -> Void) {
            queue.async { [self] in
                guard isBuilt, session.isRunning, onPhoto == nil else { return done(nil, 0) }
                onPhoto = done
                turns = level.map { (Int($0.videoRotationAngleForHorizonLevelCapture.rounded()) / 90 + 3) % 4 } ?? 0
                let wishes = AVCapturePhotoSettings()
                // A flash in a paper is a white spot over the drawing.
                wishes.flashMode = .off
                wishes.maxPhotoDimensions = photos.maxPhotoDimensions
                photos.capturePhoto(with: wishes, delegate: self)
            }
        }

        private func build() {
            guard let device = Self.back, let input = try? AVCaptureDeviceInput(device: device) else { return }
            session.beginConfiguration()
            session.sessionPreset = .photo
            guard session.canAddInput(input), session.canAddOutput(photos), session.canAddOutput(frames) else { return session.commitConfiguration() }
            session.addInput(input)
            session.addOutput(photos)
            session.addOutput(frames)
            level = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
            frames.alwaysDiscardsLateVideoFrames = true
            frames.setSampleBufferDelegate(self, queue: queue)
            for connection in [photos.connection(with: .video), frames.connection(with: .video)] {
                if let connection, connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            }
            session.commitConfiguration()
            // From here on the camera has the format it is to work in. A change of format would take away the zoom, and the sizes are the format's.
            // Twelve million points are plenty for the smallest text, and a larger picture only takes longer.
            let sizes = device.activeFormat.supportedMaxPhotoDimensions
            if let size = sizes.filter({ $0.width <= 4200 }).max(by: { $0.width < $1.width }) { photos.maxPhotoDimensions = size }
            if (try? device.lockForConfiguration()) != nil {
                if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
                if device.isAutoFocusRangeRestrictionSupported { device.autoFocusRangeRestriction = .near }
                if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
                // Together the lenses begin with the widest, that bends the paper. The usual one comes next.
                if device.constituentDevices.first?.deviceType == .builtInUltraWideCamera, let usual = device.virtualDeviceSwitchOverVideoZoomFactors.first {
                    device.videoZoomFactor = CGFloat(truncating: usual)
                }
                device.unlockForConfiguration()
            }
            isBuilt = true
        }
    }
}

nonisolated extension PaperLens.Camera: AVCapturePhotoCaptureDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?) {
        let picture = photo.fileDataRepresentation().flatMap(PaperPicture.read)
        queue.async { [self] in
            onPhoto?(picture, turns)
            onPhoto = nil
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput frame: CMSampleBuffer, from connection: AVCaptureConnection) {
        // Six times a second is as good as always, and keeps the phone cool.
        guard CACurrentMediaTime() - lastLook > 0.16, let picture = CMSampleBufferGetImageBuffer(frame) else { return }
        lastLook = CACurrentMediaTime()
        onSees(PaperCheck.glance(at: CIImage(cvPixelBuffer: picture)))
    }
}

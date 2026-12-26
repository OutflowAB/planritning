import ARKit
import RoomPlan
import SwiftUI

/// RoomPlan's own scanning view: live coaching ("move closer", "slow down") and the room
/// building up in 3D. Setting `stopRequested` ends the scan; RoomPlan then processes it and
/// `onFinish` receives the finished room.
struct RoomCaptureScreen: UIViewRepresentable {
    var stopRequested: Bool
    /// RoomPlan's own small model at the foot of the picture. Off when something else lies there.
    var showsModel = true
    /// What RoomPlan has found so far, as often as it has something new.
    var onProgress: (CapturedRoom) -> Void = { _ in }
    /// The session that RoomPlan scans in, once, when the scan has begun. To look at, not to change.
    var onSession: (ARSession) -> Void = { _ in }
    var onFinish: (Result<CapturedRoom, any Error>) -> Void
    /// Called just before `onFinish` when the scan ended by itself but still gave a room.
    var onLimitReached: () -> Void = {}
    /// Called after it, with why.
    var onEndedEarly: (any Error) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish, onLimitReached: onLimitReached)
    }

    func makeUIView(context: Context) -> RoomCaptureView {
        let view = RoomCaptureView(frame: .zero)
        view.delegate = context.coordinator
        view.captureSession.delegate = context.coordinator
        view.isModelEnabled = showsModel
        view.captureSession.run(configuration: RoomCaptureSession.Configuration())
        onSession(view.captureSession.arSession)
        return view
    }

    func updateUIView(_ view: RoomCaptureView, context: Context) {
        context.coordinator.onFinish = onFinish
        context.coordinator.onProgress = onProgress
        context.coordinator.onLimitReached = onLimitReached
        context.coordinator.onEndedEarly = onEndedEarly
        if stopRequested, !context.coordinator.isStopped {
            context.coordinator.isStopped = true
            view.captureSession.stop()
        }
    }

    static func dismantleUIView(_ view: RoomCaptureView, coordinator: Coordinator) {
        if !coordinator.isStopped {
            view.captureSession.stop()
        }
    }

    // NSCoding (inherited by the delegate protocol) needs a stable Objective-C name for a nested class.
    @objc(SMRoomCaptureCoordinator)
    final class Coordinator: NSObject, @preconcurrency RoomCaptureViewDelegate, RoomCaptureSessionDelegate {
        var onFinish: (Result<CapturedRoom, any Error>) -> Void
        var onProgress: (CapturedRoom) -> Void = { _ in }
        var onLimitReached: () -> Void
        var onEndedEarly: (any Error) -> Void = { _ in }
        var isStopped = false

        init(onFinish: @escaping (Result<CapturedRoom, any Error>) -> Void, onLimitReached: @escaping () -> Void) {
            self.onFinish = onFinish
            self.onLimitReached = onLimitReached
            super.init()
        }

        // The delegate protocol inherits NSCoding; this object is never archived.
        nonisolated required init?(coder: NSCoder) { nil }
        nonisolated func encode(with coder: NSCoder) {}

        // Apple does not say which thread this comes on.
        nonisolated func captureSession(_ session: RoomCaptureSession, didUpdate room: CapturedRoom) {
            Task { @MainActor in onProgress(room) }
        }

        func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: (any Error)?) -> Bool {
            true
        }

        func captureView(didPresent processedResult: CapturedRoom, error: (any Error)?) {
            if let error {
                // Too big a scene ends the scan, and so do heat and a phone that lost its place, but RoomPlan still
                // builds the room scanned so far.
                if (error as? RoomCaptureSession.CaptureError) == .exceedSceneSizeLimit || !processedResult.walls.isEmpty {
                    onLimitReached()
                    onEndedEarly(error)
                    onFinish(.success(processedResult))
                } else {
                    onFinish(.failure(error))
                }
            } else {
                onFinish(.success(processedResult))
            }
        }
    }
}

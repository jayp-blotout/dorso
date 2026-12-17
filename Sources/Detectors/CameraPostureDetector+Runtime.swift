import AVFoundation

/// Camera system calls, replaceable so tests can drive the detector without hardware.
extension CameraPostureDetector {
    struct Runtime {
        var authorizationStatus: () -> AVAuthorizationStatus
        var requestAccess: (@escaping (Bool) -> Void) -> Void
        var customSessionFactory: (() -> AVCaptureSession)?
        var startRunning: (AVCaptureSession, @escaping (Bool) -> Void) -> Void
        var stopRunning: (AVCaptureSession) -> Void

        static let live = Runtime(
            authorizationStatus: { AVCaptureDevice.authorizationStatus(for: .video) },
            requestAccess: { completion in
                AVCaptureDevice.requestAccess(for: .video, completionHandler: completion)
            },
            customSessionFactory: nil,
            startRunning: { session, completion in
                session.startRunning()
                completion(session.isRunning)
            },
            stopRunning: { session in
                session.stopRunning()
            }
        )
    }
}

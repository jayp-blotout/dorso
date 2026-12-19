import AVFoundation
import Foundation

/// Why the camera samples every frame; any reason keeps it at full speed.
enum FullSpeedReason: Hashable {
    case guidedReset
    case liveView
}

/// Live view plumbing for `CameraPostureDetector`, safe from any queue.
final class CameraLiveHooks: @unchecked Sendable {
    private let lock = NSLock()
    private var frameHandler: ((LiveFrame) -> Void)?
    private var sessionHandler: ((AVCaptureSession?) -> Void)?
    private var previewing = false
    private var onBattery = false
    private weak var session: AVCaptureSession?

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    var onLiveFrame: ((LiveFrame) -> Void)? {
        get { locked { frameHandler } }
        set { locked { frameHandler = newValue } }
    }

    var onSessionChange: ((AVCaptureSession?) -> Void)? {
        get { locked { sessionHandler } }
        set { locked { sessionHandler = newValue } }
    }

    var isPreviewing: Bool {
        get { locked { previewing } }
        set { locked { previewing = newValue } }
    }

    /// The power state of the last frame-rate cap, so opening the Live view can restore it on close.
    var lastOnBattery: Bool {
        get { locked { onBattery } }
        set { locked { onBattery = newValue } }
    }

    /// The running capture session, for a preview opened after it started.
    var currentSession: AVCaptureSession? { locked { session } }

    /// Called on main by the detector; repeated calls with the same session are dropped.
    func sessionChanged(_ newSession: AVCaptureSession?) {
        let handler = locked { () -> ((AVCaptureSession?) -> Void)? in
            guard session !== newSession else { return nil }
            session = newSession
            return sessionHandler
        }
        handler?(newSession)
    }

    /// Called on the capture queue for every analyzed frame. Free while no handler is set.
    func publish(_ frame: PoseFrame, reading: PostureReading?, at time: TimeInterval) {
        guard let handler = onLiveFrame else { return }
        let metrics = frame.isPersonVisible ? PoseMetrics(frame: frame) : nil
        handler(LiveFrame(pose: frame, metrics: metrics, reading: reading, time: time))
    }
}

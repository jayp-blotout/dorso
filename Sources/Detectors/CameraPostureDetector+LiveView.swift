import AVFoundation

extension CameraPostureDetector {
    /// Pose stream for the Live view, called on the capture queue. Nil costs nothing.
    var onLiveFrame: ((LiveFrame) -> Void)? {
        get { liveHooks.onLiveFrame }
        set { liveHooks.onLiveFrame = newValue }
    }

    /// The capture session as the camera starts (non-nil) and stops (nil); called on main.
    var onCaptureSessionChange: ((AVCaptureSession?) -> Void)? {
        get { liveHooks.onSessionChange }
        set { liveHooks.onSessionChange = newValue }
    }

    var currentCaptureSession: AVCaptureSession? { liveHooks.currentSession }

    func requestFullSpeed(_ reason: FullSpeedReason, _ enabled: Bool) {
        captureQueue.async {
            if enabled {
                self.fullSpeedReasons.insert(reason)
            } else {
                self.fullSpeedReasons.remove(reason)
            }
        }
    }

    /// Guided reset's full-speed switch; closing it no longer cancels the Live view's.
    func setFullSpeed(_ enabled: Bool) {
        requestFullSpeed(.guidedReset, enabled)
    }

    /// STUB (Builder L): also set `liveHooks.isPreviewing` and re-cap `activeDevice` on `sessionQueue`.
    func setLiveView(_ active: Bool) {
        requestFullSpeed(.liveView, active)
    }

    /// Every frame-rate cap goes through here. STUB (Builder L): use the preview rate while previewing.
    func capFrameRate(_ device: AVCaptureDevice, onBattery: Bool) {
        CameraFrameAnalysis.capFrameRate(of: device, maxRate: SamplingPolicy.cameraFrameRate(onBattery: onBattery))
    }
}

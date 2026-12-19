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

    /// Live view open: every frame analyzed, preview-rate video; closed: back to the power cap.
    func setLiveView(_ active: Bool) {
        liveHooks.isPreviewing = active
        requestFullSpeed(.liveView, active)
        sessionQueue.async {
            guard let device = self.activeDevice else { return }
            self.capFrameRate(device, onBattery: self.liveHooks.lastOnBattery)
        }
    }

    /// Every frame-rate cap goes through here, so a power change or camera restart keeps the preview smooth.
    func capFrameRate(_ device: AVCaptureDevice, onBattery: Bool) {
        liveHooks.lastOnBattery = onBattery
        let rate = SamplingPolicy.cameraFrameRate(onBattery: onBattery, previewing: liveHooks.isPreviewing)
        CameraFrameAnalysis.capFrameRate(of: device, maxRate: rate)
    }
}

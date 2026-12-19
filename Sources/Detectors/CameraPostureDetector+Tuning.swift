import Foundation

extension CameraPostureDetector {
    /// Builds the analyzer inside beginMonitoring's capture-queue block, with personal limits applied.
    static func makeAnalyzer(for calibration: CameraCalibrationData, deadZone: Double) -> PostureAnalyzer? {
        guard let skeleton = calibration.skeleton else { return nil }
        var analyzer = PostureAnalyzer(baseline: skeleton, deadZone: deadZone)
        analyzer.retune(deadZone: deadZone, tuning: calibration.tuning)
        return analyzer
    }

    /// Tolerance changed: new dead zone and limits re-derived for it, atomically on the capture queue.
    func retuneAnalyzer(deadZone: Double) {
        captureQueue.async { self.analyzer?.retune(deadZone: deadZone, tuning: self.calibrationData?.tuning) }
    }

    /// Main thread. Applies new tuning without resetting the analyzer's smoothing or hysteresis.
    /// Written on the capture queue, where handlePose reads calibrationData every frame.
    func setPersonalTuning(_ tuning: PersonalTuning?) {
        captureQueue.async {
            self.calibrationData?.tuning = tuning
            guard let deadZone = self.analyzer?.deadZone else { return }
            self.analyzer?.retune(deadZone: deadZone, tuning: tuning)
        }
    }
}

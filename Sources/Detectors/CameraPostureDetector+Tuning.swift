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
        let tuning = calibrationData?.tuning
        captureQueue.async { self.analyzer?.retune(deadZone: deadZone, tuning: tuning) }
    }

    /// Main thread. Applies new tuning without resetting the analyzer's smoothing or hysteresis.
    func setPersonalTuning(_ tuning: PersonalTuning?) {
        calibrationData?.tuning = tuning
        captureQueue.async {
            guard let deadZone = self.analyzer?.deadZone else { return }
            self.analyzer?.retune(deadZone: deadZone, tuning: tuning)
        }
    }
}

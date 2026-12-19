import Foundation

extension AppDelegate {
    func captureTuningSample(_ kind: TuningKind, metrics: PoseMetrics) {
        let capture = TuningCapture(
            id: UUID(), kind: kind, metrics: metrics, recordedAt: Date(), deadZone: Double(activeDeadZone))
        applyTrackingAction(.tuningSampleCaptured(capture))
    }

    func removeTuningSample(id: UUID) { applyTrackingAction(.tuningSampleRemoved(id)) }
    func resetTuning() { applyTrackingAction(.tuningReset) }
    func setTuningEnabled(_ enabled: Bool) { applyTrackingAction(.tuningEnabledChanged(enabled)) }
    func clearTuningResult() { applyTrackingAction(.tuningResultCleared) }

    func tuningSnapshot(for state: TrackingFeature.State) -> TuningSnapshot {
        TuningSnapshot.make(state: state, deadZone: Double(activeDeadZone))
    }

    func performTuningEffect(_ intent: TrackingFeature.EffectIntent) {
        switch intent {
        case .applyPersonalTuning(let tuning):
            cameraDetector.setPersonalTuning(tuning)
        case .persistPersonalTuning(let tuning):
            // The store already holds the tuned calibration; only its own desk is written.
            guard let calibration = cameraCalibration else { return }
            deskStore.updateActiveTuning(tuning, matching: calibration, forKey: DisplayMonitor.getCurrentConfigKey())
        default:
            break
        }
    }
}

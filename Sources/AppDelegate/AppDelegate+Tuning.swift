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
        case .persistPersonalTuning:
            break  // STUB (Builder T): DeskStore.updateActiveTuning, guarded per D9
        default:
            break
        }
    }
}

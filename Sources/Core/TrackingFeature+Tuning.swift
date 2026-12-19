import ComposableArchitecture
import Foundation

extension TrackingFeature.State {
    /// Personal tuning travels with the camera calibration (desk switch, reconnect, recalibrate).
    var tuning: PersonalTuning? { cameraCalibration?.tuning }
}

extension TrackingFeature {
    func reduceTuning(into state: inout State, action: Action) -> Effect<Action> {
        switch action {
        case .tuningSampleCaptured(let capture):
            return tuningSampleCaptured(&state, capture)
        case .tuningSampleRemoved(let id):
            guard var tuning = state.tuning, tuning.samples.contains(where: { $0.id == id }) else { return .none }
            tuning.samples.removeAll { $0.id == id }
            tuning.refusedConflicts = 0
            state.lastTuningResult = .sampleRemoved
            return applyTuning(&state, tuning)
        case .tuningReset:
            guard state.cameraCalibration != nil else { return .none }
            state.lastTuningResult = .reset
            return applyTuning(&state, nil)
        case .tuningEnabledChanged(let enabled):
            guard state.cameraCalibration != nil, state.tuning != nil || !enabled else { return .none }
            var tuning = state.tuning ?? PersonalTuning()
            tuning.isEnabled = enabled
            return applyTuning(&state, tuning)
        case .tuningResultCleared:
            state.lastTuningResult = nil
            return .none
        default:
            return .none
        }
    }

    private func tuningSampleCaptured(_ state: inout State, _ capture: TuningCapture) -> Effect<Action> {
        guard let skeleton = state.cameraCalibration?.skeleton else {
            state.lastTuningResult = .refused(.noSkeleton)
            return .none
        }
        let evaluation = PersonalTuningEngine.evaluate(capture, tuning: state.tuning, baseline: skeleton)
        state.lastTuningResult = evaluation.result
        return applyTuning(&state, evaluation.tuning)
    }

    /// Stores tuning on the calibration, then retunes the detector and saves it to the desk.
    private func applyTuning(_ state: inout State, _ tuning: PersonalTuning?) -> Effect<Action> {
        guard state.cameraCalibration != nil, state.tuning != tuning else { return .none }
        state.cameraCalibration?.tuning = tuning
        return perform(.applyPersonalTuning(tuning), .persistPersonalTuning(tuning))
    }
}

import ComposableArchitecture
import Foundation

extension TrackingFeature.State {
    /// Personal tuning travels with the camera calibration (desk switch, reconnect, recalibrate).
    var tuning: PersonalTuning? { cameraCalibration?.tuning }
}

extension TrackingFeature {
    /// STUB (Builder T): evaluate/remove/reset/enable; write `state.cameraCalibration?.tuning`
    /// and `state.lastTuningResult`; emit `.applyPersonalTuning` + `.persistPersonalTuning`.
    func reduceTuning(into state: inout State, action: Action) -> Effect<Action> {
        if case .tuningResultCleared = action { state.lastTuningResult = nil }
        return .none
    }
}

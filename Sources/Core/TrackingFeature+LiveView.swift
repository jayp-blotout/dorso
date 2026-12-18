import ComposableArchitecture
import Foundation

extension TrackingFeature {
    func reduceLiveView(into state: inout State, action: Action) -> Effect<Action> {
        guard case .setLiveViewWarningSuppression(let suppress) = action,
            state.liveViewSuppressesWarnings != suppress
        else { return .none }
        state.liveViewSuppressesWarnings = suppress
        return perform(.updateBlur)
    }
}

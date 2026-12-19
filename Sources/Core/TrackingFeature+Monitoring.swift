import ComposableArchitecture
import Foundation

extension TrackingFeature {
    func reduceMonitoring(into state: inout State, action: Action) -> Effect<Action> {
        switch action {
        case .postureReadingReceived(let reading):
            return postureReadingReceived(&state, reading)
        case .awayStateChanged(let isAway):
            return awayStateChanged(&state, isAway)
        case .initialSetupEvaluated(let profile, let profileCameraAvailable):
            return initialSetupEvaluated(&state, cameraProfile: profile, profileCameraAvailable: profileCameraAvailable)
        case .startMonitoringRequested(let isConnected):
            let source = state.manualSource
            state.activeSource = source
            state.lastPostureReadingTime = nil
            let result = PostureEngine.stateWhenMonitoringStarts(
                isMarketingMode: state.isMarketingMode,
                trackingSource: source,
                isCalibrated: state.isCalibrated(source),
                isConnected: isConnected
            )
            state.appState = result.newState
            return result.shouldBeginMonitoringSession ? perform(.beginMonitoringSession) : .none
        case .timedPauseRequested(let until):
            guard state.appState != .disabled, state.appState != .calibrating else { return .none }
            state.timedPauseEnd = until
            return perform(.scheduleTimedPauseEnd(until))
        case .timedPauseDeadlineReached(let deadline):
            guard state.timedPauseEnd == deadline else { return .none }
            return endTimedPause(&state)
        case .timedPauseEnded:
            guard state.timedPauseEnd != nil else { return .none }
            return endTimedPause(&state)
        default:
            return .none
        }
    }

    private func postureReadingReceived(_ state: inout State, _ reading: PostureReading) -> Effect<Action> {
        guard state.effectiveAppState == .monitoring else { return .none }

        if state.isMarketingMode {
            state.monitoringState.isCurrentlySlouching = false
            state.monitoringState.postureWarningIntensity = 0
            state.monitoringState.consecutiveBadFrames = 0
            return perform(.syncUI, .updateBlur)
        }

        let actualElapsed: TimeInterval?
        if let last = state.lastPostureReadingTime {
            let raw = reading.timestamp.timeIntervalSince(last)
            actualElapsed = min(max(0, raw), 2.0)
        } else {
            actualElapsed = nil
        }
        state.lastPostureReadingTime = reading.timestamp

        let result = PostureEngine.processReading(
            reading,
            state: state.monitoringState,
            config: state.postureConfig,
            currentTime: reading.timestamp,
            frameInterval: actualElapsed ?? 0
        )
        state.monitoringState = result.newState

        let intents = Self.intents(
            for: result.effects, hasElapsed: actualElapsed != nil, suppressed: state.liveViewSuppressesWarnings)
        return perform(intents)
    }

    /// Engine effects as runtime intents. Deliberate test slouches in the Live view
    /// ("Pause warnings while open") never count toward analytics or slouch events.
    static func intents(
        for effects: [PostureEngineEffect], hasElapsed: Bool, suppressed: Bool
    ) -> [EffectIntent] {
        effects.compactMap { effect in
            switch effect {
            case .trackAnalytics(let interval, let isSlouching):
                return hasElapsed && !suppressed ? .trackAnalytics(interval: interval, isSlouching: isSlouching) : nil
            case .recordSlouchEvent:
                return suppressed ? nil : .recordSlouchEvent
            case .updateUI:
                return .syncUI
            case .updateBlur:
                return .updateBlur
            }
        }
    }

    private func awayStateChanged(_ state: inout State, _ isAway: Bool) -> Effect<Action> {
        guard !state.isMarketingMode else { return .none }

        // Back at the desk after the camera was switched off: restart like an unlock.
        if !isAway, state.appState == .paused(.away) {
            state.appState = PostureEngine.stateWhenReturningFromAway(
                isOnBattery: state.isOnBattery,
                pauseOnBatteryEnabled: state.pauseOnBatteryEnabled
            )
            return state.appState == .monitoring ? perform(.startMonitoring, .syncUI) : perform(.syncUI)
        }

        guard state.effectiveAppState == .monitoring else { return .none }

        // Nobody in view of the camera: switch it off until the keyboard or trackpad is used.
        // The pause itself carries "away"; leaving monitoring clears the session state.
        if isAway, state.activeSource == .camera {
            state.appState = .paused(.away)
            return perform(.syncUI, .updateBlur)
        }

        let result = PostureEngine.processAwayChange(
            isAway: isAway,
            state: state.monitoringState
        )
        state.monitoringState = result.newState

        guard result.shouldUpdateUI else { return .none }
        return perform(.syncUI, .updateBlur)
    }

    private func initialSetupEvaluated(
        _ state: inout State,
        cameraProfile: ProfileData?,
        profileCameraAvailable: Bool
    ) -> Effect<Action> {
        let result = PostureEngine.stateWhenInitialSetupRuns(
            isMarketingMode: state.isMarketingMode,
            trackingSource: state.activeSource,
            hasCameraProfile: cameraProfile != nil,
            profileCameraAvailable: profileCameraAvailable,
            hasValidAirPodsCalibration: state.airPodsCalibration?.isValid ?? false
        )
        if result.shouldApplyStartupCameraProfile, let cameraProfile {
            state.applyCameraProfile(cameraProfile)
        }

        var intents: [EffectIntent] = []
        if result.shouldStartMonitoring {
            intents.append(.startMonitoring)
        }
        if result.shouldShowOnboarding {
            intents.append(.showOnboarding)
        }
        return perform(intents)
    }

    // MARK: - Timed Pause

    private func endTimedPause(_ state: inout State) -> Effect<Action> {
        state.timedPauseEnd = nil
        // The detector was stopped for the pause; resume into whatever
        // state the transitions underneath have settled on.
        var intents: [EffectIntent] = [.cancelTimedPauseEnd]
        if PostureEngine.shouldDetectorRun(for: state.appState, trackingSource: state.activeSource) {
            intents.append(.beginMonitoringSession)
        }
        return perform(intents)
    }
}

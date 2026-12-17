import ComposableArchitecture
import Foundation
import Testing

@testable import DorsoCore

@Suite("User activity")
struct UserActivityTests {
    @Test func inputBeforeWatchingStartedDoesNotCount() {
        // Last touched 10 s ago, watching for 4 s: that touch was before going away.
        #expect(UserActivityObserver.hasInteracted(secondsSinceLastInput: 10, watchingFor: 4) == false)
    }

    @Test func inputSinceWatchingStartedCounts() {
        #expect(UserActivityObserver.hasInteracted(secondsSinceLastInput: 0.3, watchingFor: 4))
    }

    @Test func checkFiresOnceAndStops() {
        let observer = UserActivityObserver()
        var clock: TimeInterval = 100
        observer.now = { clock }
        var fired = 0
        observer.onActivity = { fired += 1 }
        observer.secondsSinceLastInput = { 0.2 }
        observer.startWatching()
        clock = 101  // touched the trackpad 0.2 s ago, a second into watching
        observer.check()
        observer.check()
        #expect(fired == 1)
        #expect(observer.isWatching == false)
    }

    @Test func noInputKeepsWatching() {
        let observer = UserActivityObserver()
        var fired = false
        observer.onActivity = { fired = true }
        observer.secondsSinceLastInput = { .infinity }
        observer.startWatching()
        observer.check()
        #expect(fired == false)
        #expect(observer.isWatching)
        observer.stopWatching()
    }
}

@Suite("Away pause")
struct AwayPauseTests {
    private func monitoring(source: TrackingSource = .camera) -> TrackingFeature.State {
        var state = TrackingFeature.State()
        state.appState = .monitoring
        state.activeSource = source
        state.manualSource = source
        return state
    }

    private func send(_ action: TrackingFeature.Action, to state: inout TrackingFeature.State) {
        _ = TrackingFeature().reduce(into: &state, action: action)
    }

    @Test func goingAwaySwitchesTheCameraOff() {
        var state = monitoring()
        send(.awayStateChanged(true), to: &state)
        #expect(state.appState == .paused(.away))
        #expect(PostureEngine.shouldDetectorRun(for: state.appState, trackingSource: .camera) == false)
    }

    @Test func comingBackResumesMonitoring() {
        var state = monitoring()
        send(.awayStateChanged(true), to: &state)
        send(.awayStateChanged(false), to: &state)
        #expect(state.appState == .monitoring)
    }

    @Test func unpluggedWhileAwayResumesIntoTheBatteryPause() {
        var state = monitoring()
        state.pauseOnBatteryEnabled = true
        send(.awayStateChanged(true), to: &state)
        state.isOnBattery = true
        send(.awayStateChanged(false), to: &state)
        #expect(state.appState == .paused(.onBattery))
    }

    @Test func airPodsHaveNoAwayPause() {
        var state = monitoring(source: .airpods)
        send(.awayStateChanged(true), to: &state)
        #expect(state.appState == .monitoring)
    }

    @Test func awayIsStickyAgainstDeviceChanges() {
        #expect(PauseReason.away.isSticky)
        #expect(AppState.paused(.away).isStickyPause)
    }

    @Test func comingBackDoesNothingWhenNotAway() {
        var state = monitoring()
        state.appState = .paused(.screenLocked)
        send(.awayStateChanged(false), to: &state)
        #expect(state.appState == .paused(.screenLocked))
    }

    @Test func awayStatusIsLocalized() {
        let ui = PostureUIState.derive(
            from: .paused(.away), isCalibrated: true, isCurrentlyAway: true, isCurrentlySlouching: false,
            trackingSource: .camera, isOnFallback: false)
        #expect(!ui.statusText.hasPrefix("status."))
        #expect(ui.icon == .away)
    }
}

@Suite("Power")
struct PowerTests {
    @Test func returningFromAwayRespectsTheBatteryPause() {
        #expect(
            PostureEngine.stateWhenReturningFromAway(isOnBattery: true, pauseOnBatteryEnabled: true)
                == .paused(.onBattery))
        #expect(
            PostureEngine.stateWhenReturningFromAway(isOnBattery: true, pauseOnBatteryEnabled: false) == .monitoring)
        #expect(
            PostureEngine.stateWhenReturningFromAway(isOnBattery: false, pauseOnBatteryEnabled: true) == .monitoring)
    }

    @Test func pluggingInResumesFromTheBatteryPause() {
        let result = PostureEngine.stateWhenPowerSourceChanges(
            currentState: .paused(.onBattery), isOnBattery: false, pauseOnBatteryEnabled: true)
        #expect(result.newState == .monitoring)
        #expect(result.shouldRestartMonitoring)
    }
}

@Suite("Sampling policy")
struct SamplingPolicyTests {
    private func interval(
        base: Double = 0.1, battery: Bool = false, away: Bool = false, fullSpeed: Bool = false, stable: Double? = nil
    ) -> Double {
        SamplingPolicy.interval(
            base: base, onBattery: battery, isAway: away, needsFullSpeed: fullSpeed, stableFor: stable)
    }

    @Test func steadyGoodPostureIsSampledSlowly() {
        #expect(interval(stable: 5) == 0.5)
        #expect(interval(stable: 1) == 0.1)  // not settled yet
    }

    @Test func slouchingOrCalibratingIsFullSpeed() {
        #expect(interval(base: 0.5, fullSpeed: true, stable: 10) == 0.1)
    }

    @Test func slowerDetectionModesAreRespected() {
        #expect(interval(base: 0.25) == 0.25)
        #expect(interval(base: 0.5, stable: 5) == 0.5)
    }

    @Test func batteryHalvesEveryRate() {
        #expect(interval(battery: true) == 0.2)
        #expect(interval(battery: true, fullSpeed: true) == 0.2)
        #expect(interval(battery: true, stable: 5) == 1)
        #expect(interval(battery: true, away: true) == 2)
    }

    @Test func cameraRateMatchesTheFastestSampling() {
        #expect(SamplingPolicy.cameraFrameRate(onBattery: false) == 10)
        #expect(SamplingPolicy.cameraFrameRate(onBattery: true) == 5)
    }
}

@Suite("MovingAverage")
struct MovingAverageTests {
    @Test func averagesTheLastWindow() {
        var average = MovingAverage(window: 3)
        #expect(average.add(3) == 3)
        #expect(average.add(6) == 4.5)
        #expect(average.add(9) == 6)
        #expect(average.add(12) == 9)  // 3 dropped
    }

    @Test func resetStartsOver() {
        var average = MovingAverage(window: 3)
        _ = average.add(100)
        average.reset()
        #expect(average.add(1) == 1)
    }
}

@Suite("Away and screen lock")
struct AwayLockTests {
    @Test func lockingWhileAwayLetsTheLockTakeOver() {
        let lock = PostureEngine.stateWhenScreenLocks(
            currentState: .paused(.away), trackingSource: .camera, stateBeforeLock: nil)
        #expect(lock.newState == .paused(.screenLocked))
        let unlock = PostureEngine.stateWhenScreenUnlocks(
            currentState: lock.newState, stateBeforeLock: lock.stateBeforeLock)
        #expect(unlock.newState == .monitoring)
        #expect(unlock.shouldRestartMonitoring)
    }

    @Test func heldBadInsideTheBandKeepsWarning() {
        var slouch = PostureMonitoringState()
        slouch.isCurrentlySlouching = true
        let result = HeadPitchPosture.evaluate(
            pitchDelta: -0.17, threshold: 0.2, maxExcessForFullSeverity: 0.3, wasBad: true)
        #expect(result.isBad && result.severity > 0)
        #expect(slouch.isCurrentlySlouching)
    }
}

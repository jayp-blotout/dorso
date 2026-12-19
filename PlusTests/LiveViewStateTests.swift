import AVFoundation
import ComposableArchitecture
import Foundation
import Testing

@testable import DorsoCore

private func monitoringState(skeleton: Bool = true) -> TrackingFeature.State {
    var state = TrackingFeature.State()
    state.appState = .monitoring
    if skeleton {
        var calibration = CameraCalibrationData(
            goodPostureY: 0.6, badPostureY: 0.5, neutralY: 0.6, postureRange: 0.1, cameraID: "cam")
        calibration.skeleton = LiveViewFixtures.baseline
        state.cameraCalibration = calibration
    }
    return state
}

enum LiveViewFixtures {
    static let baseline = SkeletonBaseline(
        headHeight: .init(neutral: 0.5, spread: 0.03),
        headForward: .init(neutral: 0.3, spread: 0.02),
        shoulderTilt: .init(neutral: 0, spread: 0.03),
        headPitch: .init(neutral: 0.4, spread: 0.05),
        neutralNoseY: 0.6)

    static func frame(time: TimeInterval, person: Bool = true, reading: PostureReading? = nil) -> LiveFrame {
        let pose =
            person
            ? PoseFrame(
                nose: CGPoint(x: 0.5, y: 0.6), leftEye: CGPoint(x: 0.47, y: 0.63), rightEye: CGPoint(x: 0.53, y: 0.63),
                leftShoulder: CGPoint(x: 0.35, y: 0.35), rightShoulder: CGPoint(x: 0.65, y: 0.35))
            : PoseFrame()
        return LiveFrame(
            pose: pose, metrics: person ? PoseMetrics(frame: pose) : nil, reading: reading, time: time)
    }
}

@Suite("Live view availability")
struct LiveViewAvailabilityTests {
    private func resolve(
        _ state: TrackingFeature.State,
        permission: LiveViewAvailability.CameraPermission = .granted,
        hasCamera: Bool = true,
        hasFrames: Bool = true
    ) -> LiveViewAvailability {
        LiveViewAvailability.resolve(state: state, permission: permission, hasCamera: hasCamera, hasFrames: hasFrames)
    }

    @Test func liveWithAndWithoutSkeleton() {
        #expect(resolve(monitoringState()) == .live(hasSkeleton: true))
        #expect(resolve(monitoringState(skeleton: false)) == .live(hasSkeleton: false))
    }

    @Test func startingUntilTheFirstFrame() {
        #expect(resolve(monitoringState(), hasFrames: false) == .startingCamera)
    }

    @Test func airPodsComeFirst() {
        var state = monitoringState()
        state.activeSource = .airpods
        #expect(resolve(state, permission: .denied) == .airPods)
    }

    @Test func permissionAndCamera() {
        #expect(resolve(monitoringState(), permission: .denied) == .permissionDenied)
        #expect(resolve(monitoringState(), hasCamera: false) == .noCamera)
        #expect(resolve(monitoringState(), permission: .notDetermined) == .live(hasSkeleton: true))
    }

    @Test func appStates() {
        var state = monitoringState()
        state.appState = .disabled
        #expect(resolve(state) == .disabled)
        state.appState = .calibrating
        #expect(resolve(state) == .calibrating)
        state.appState = .paused(.noProfile)
        #expect(resolve(state) == .notCalibrated)
        state.appState = .paused(.away)
        #expect(resolve(state) == .paused(.away))
        state.appState = .paused(.screenLocked)
        #expect(resolve(state) == .paused(.other))
    }

    @Test func timedPauseMasksMonitoring() {
        var state = monitoringState()
        state.timedPauseEnd = Date(timeIntervalSince1970: 1000)
        #expect(resolve(state) == .paused(.timed))
    }

    @Test func everyEmptyStateHasLocalizedCopy() {
        let states: [LiveViewAvailability] = [
            .airPods, .permissionDenied, .noCamera, .disabled, .notCalibrated, .calibrating,
            .paused(.away), .paused(.timed), .paused(.other), .startingCamera,
        ]
        for availability in states {
            let text = LiveViewCopy.empty(availability)
            #expect(text != nil)
            #expect(text?.hasPrefix("live.") == false)
            if let action = LiveViewCopy.emptyAction(availability) {
                #expect(!action.hasPrefix("live."))
            }
        }
        #expect(LiveViewCopy.empty(.live(hasSkeleton: true)) == nil)
    }
}

@Suite("Live view status")
struct LiveStatusTests {
    @Test func storeWarningWins() {
        var state = monitoringState()
        state.monitoringState.isCurrentlySlouching = true
        state.monitoringState.currentIssue = .leaningIn
        #expect(LiveStatus.resolve(state: state, frame: LiveViewFixtures.frame(time: 0)) == .bad(.leaningIn))
    }

    @Test func driftingBeforeTheWarning() {
        let reading = PostureReading(timestamp: Date(), isBadPosture: false, severity: 0.3)
        let frame = LiveViewFixtures.frame(time: 0, reading: reading)
        #expect(LiveStatus.resolve(state: monitoringState(), frame: frame) == .drifting)
    }

    @Test func goodAndNobody() {
        #expect(LiveStatus.resolve(state: monitoringState(), frame: LiveViewFixtures.frame(time: 0)) == .good)
        let empty = LiveViewFixtures.frame(time: 0, person: false)
        #expect(LiveStatus.resolve(state: monitoringState(), frame: empty) == .noPerson)
        #expect(LiveStatus.resolve(state: monitoringState(), frame: nil) == .noPerson)
    }

    @Test func everyStatusIsLocalized() {
        let statuses: [LiveStatus] = [.noPerson, .good, .drifting, .bad(nil)] + PostureIssue.allCases.map { .bad($0) }
        for status in statuses {
            #expect(!LiveViewCopy.status(status).hasPrefix("live."))
        }
    }
}

@Suite("Live frame throttle")
struct LiveFrameThrottleTests {
    @Test func firstFrameShowsEverything() {
        var throttle = LiveFrameThrottle()
        #expect(throttle.decide(at: 10) == .init(overlay: true, numbers: true))
    }

    @Test func tenHertzStreamGivesCalmNumbers() {
        var throttle = LiveFrameThrottle()
        var overlays = 0
        var numbers = 0
        for index in 0..<20 {
            let decision = throttle.decide(at: Double(index) * 0.1)
            overlays += decision.overlay ? 1 : 0
            numbers += decision.numbers ? 1 : 0
        }
        #expect(overlays == 20)
        #expect(numbers == 10)
    }

    @Test func burstIsCapped() {
        var throttle = LiveFrameThrottle()
        _ = throttle.decide(at: 0)
        #expect(throttle.decide(at: 0.01) == .init(overlay: false, numbers: false))
    }

    @Test func clockGoingBackwardsRestarts() {
        var throttle = LiveFrameThrottle()
        _ = throttle.decide(at: 50)
        #expect(throttle.decide(at: 1) == .init(overlay: true, numbers: true))
    }

    @Test func resetShowsTheNextFrame() {
        var throttle = LiveFrameThrottle()
        _ = throttle.decide(at: 0)
        throttle.reset()
        #expect(throttle.decide(at: 0.01) == .init(overlay: true, numbers: true))
    }
}

@Suite("Live view warning pause")
struct LiveViewSuppressionTests {
    @Test func togglingSetsAndClearsTheFlag() {
        var state = monitoringState()
        _ = TrackingFeature().reduce(into: &state, action: .setLiveViewWarningSuppression(true))
        #expect(state.liveViewSuppressesWarnings)
        _ = TrackingFeature().reduce(into: &state, action: .setLiveViewWarningSuppression(false))
        #expect(state.liveViewSuppressesWarnings == false)
    }

    @Test func flagStartsOffAndOnlyLivesInMemory() {
        #expect(TrackingFeature.State().liveViewSuppressesWarnings == false)
    }

    private let effects: [PostureEngineEffect] = [
        .trackAnalytics(interval: 0.1, isSlouching: true), .recordSlouchEvent, .updateUI, .updateBlur,
    ]

    @Test func normallyEverythingCounts() {
        let intents = TrackingFeature.intents(for: effects, hasElapsed: true, suppressed: false)
        #expect(
            intents == [.trackAnalytics(interval: 0.1, isSlouching: true), .recordSlouchEvent, .syncUI, .updateBlur])
    }

    @Test func deliberateSlouchesDontCountWhilePaused() {
        let intents = TrackingFeature.intents(for: effects, hasElapsed: true, suppressed: true)
        #expect(intents == [.syncUI, .updateBlur])
    }

    @Test func firstReadingHasNoAnalytics() {
        let intents = TrackingFeature.intents(for: effects, hasElapsed: false, suppressed: false)
        #expect(intents == [.recordSlouchEvent, .syncUI, .updateBlur])
    }

    @Test func slouchStillTrackedInStateWhilePaused() {
        var state = monitoringState()
        state.liveViewSuppressesWarnings = true
        let start = Date(timeIntervalSince1970: 1000)
        for index in 0..<15 {
            let reading = PostureReading(
                timestamp: start.addingTimeInterval(Double(index) * 0.1), isBadPosture: true, severity: 0.8,
                issue: .headDropped)
            _ = TrackingFeature().reduce(into: &state, action: .postureReadingReceived(reading))
        }
        // The pill still shows the warning; only the blur and the bookkeeping are paused.
        #expect(state.monitoringState.isCurrentlySlouching)
    }
}

@Suite("Camera live hooks")
struct CameraLiveHooksTests {
    @Test func sessionChangesAreDeduplicated() {
        let hooks = CameraLiveHooks()
        var seen: [Bool] = []
        hooks.onSessionChange = { seen.append($0 != nil) }
        let session = AVCaptureSession()
        hooks.sessionChanged(session)
        hooks.sessionChanged(session)
        #expect(hooks.currentSession === session)
        hooks.sessionChanged(nil)
        hooks.sessionChanged(nil)
        #expect(seen == [true, false])
        #expect(hooks.currentSession == nil)
    }

    @Test func publishComputesMetricsOnlyForAPerson() {
        let hooks = CameraLiveHooks()
        hooks.publish(PoseFrame(), reading: nil, at: 0)  // no handler: nothing to do
        var frames: [LiveFrame] = []
        hooks.onLiveFrame = { frames.append($0) }
        let person = LiveViewFixtures.frame(time: 1)
        hooks.publish(person.pose, reading: nil, at: 1)
        hooks.publish(PoseFrame(), reading: nil, at: 2)
        #expect(frames.count == 2)
        #expect(frames[0].metrics == person.metrics)
        #expect(frames[1].metrics == nil)
    }

    @Test func previewRateOnlyWhilePreviewing() {
        #expect(SamplingPolicy.cameraFrameRate(onBattery: true, previewing: true) == SamplingPolicy.previewFrameRate)
        #expect(SamplingPolicy.cameraFrameRate(onBattery: true, previewing: false) == 5)
        #expect(SamplingPolicy.cameraFrameRate(onBattery: false, previewing: false) == 10)
    }

    @Test func fullSpeedReasonsAreIndependent() {
        let detector = CameraPostureDetector()
        detector.setFullSpeed(true)
        detector.setLiveView(true)
        detector.setFullSpeed(false)
        #expect(detector.captureQueue.sync { detector.fullSpeedReasons } == [.liveView])
        #expect(detector.liveHooks.isPreviewing)
        detector.setLiveView(false)
        #expect(detector.captureQueue.sync { detector.fullSpeedReasons }.isEmpty)
        #expect(detector.liveHooks.isPreviewing == false)
    }
}

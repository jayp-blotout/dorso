import ComposableArchitecture
import Foundation
import Testing

@testable import DorsoCore

@Suite("Personal tuning reducer")
struct PersonalTuningReducerTests {
    typealias F = TuningFixtures

    static let calibration = CameraCalibrationData(
        goodPostureY: 0.6, badPostureY: 0.5, neutralY: 0.55, postureRange: 0.1, cameraID: "cam",
        skeleton: F.standard)

    private func state(_ calibration: CameraCalibrationData? = calibration) -> TrackingFeature.State {
        var state = TrackingFeature.State()
        state.setCameraCalibration(calibration)
        return state
    }

    private func reduce(_ state: inout TrackingFeature.State, _ actions: [TrackingFeature.Action]) {
        for action in actions { _ = TrackingFeature().reduce(into: &state, action: action) }
    }

    private let script: [TrackingFeature.Action] = [
        .tuningSampleCaptured(F.capture(.shouldWarn, F.pose(drop: 0.09), deadZone: 0.25, id: 1)),
        .tuningSampleCaptured(F.capture(.isFine, F.pose(forward: 0.1), deadZone: 0.25, id: 2)),
        .tuningSampleCaptured(F.capture(.isFine, F.pose(drop: 0.1), deadZone: 0.25, id: 3)),
        .tuningSampleCaptured(F.capture(.isFine, F.pose(tilt: 0.1), deadZone: 0.25, id: 4)),
    ]

    @Test func sameActionsGiveTheSameState() {
        var first = state()
        var second = state()
        reduce(&first, script)
        reduce(&second, script)
        #expect(first == second)
        #expect(first.tuning?.samples.map(\.id) == [F.uuid(1), F.uuid(2), F.uuid(4)])
        // The conflict on 3 is cleared by storing 4.
        #expect(first.tuning?.refusedConflicts == 0)
        #expect(first.tuning?.samples.first?.recordedAt == Date(timeIntervalSince1970: 1))
    }

    @Test func removingASampleReDerivesTheLimits() {
        var state = state()
        reduce(&state, script)
        reduce(&state, [.tuningSampleRemoved(F.uuid(1))])
        #expect(state.lastTuningResult == .sampleRemoved)
        #expect(state.tuning?.samples.map(\.id) == [F.uuid(2), F.uuid(4)])
        let snapshot = TuningSnapshot.make(state: state, deadZone: 0.25)
        #expect(snapshot.isTuned(.headHeight) == false)
        #expect(snapshot.isTuned(.headForward))
        // Unknown ids change nothing.
        let before = state
        reduce(&state, [.tuningSampleRemoved(F.uuid(99))])
        #expect(state == before)
    }

    @Test func removingASampleClearsTheConflictLockout() {
        var state = state()
        reduce(&state, Array(script.prefix(1)))
        let conflicts = (2...3).map {
            TrackingFeature.Action.tuningSampleCaptured(F.capture(.isFine, F.pose(drop: 0.1), deadZone: 0.25, id: $0))
        }
        reduce(&state, conflicts)
        #expect(state.tuning?.refusedConflicts == 2)
        reduce(&state, [.tuningSampleRemoved(F.uuid(1))])
        #expect(state.tuning?.refusedConflicts == 0)
        reduce(&state, [.tuningSampleCaptured(F.capture(.isFine, F.pose(drop: 0.13), deadZone: 0.25, id: 4))])
        guard case .saved = state.lastTuningResult else {
            Issue.record("unexpected \(String(describing: state.lastTuningResult))")
            return
        }
    }

    @Test func enablingWithoutTuningStoresNothing() {
        var state = state()
        reduce(&state, [.tuningEnabledChanged(true)])
        #expect(state.tuning == nil)
        #expect(state.cameraCalibration == Self.calibration)
    }

    @Test func resetRestoresTheOriginalCalibrationExactly() {
        var state = state()
        reduce(&state, script + [.tuningEnabledChanged(false), .tuningReset])
        #expect(state.cameraCalibration == Self.calibration)
        #expect(state.lastTuningResult == .reset)
        let snapshot = TuningSnapshot.make(state: state, deadZone: 0.25)
        let base = PersonalTuningEngine.baseLimits(F.standard, deadZone: 0.25).mapValues { EffectiveLimit(base: $0) }
        #expect(snapshot.limits == base)
    }

    @Test func disablingKeepsSamplesButStopsApplyingThem() {
        var state = state()
        reduce(&state, script + [.tuningEnabledChanged(false)])
        #expect(state.tuning?.samples.count == 3)
        #expect(TuningSnapshot.make(state: state, deadZone: 0.25).limits.values.allSatisfy { !$0.isTuned })
        reduce(&state, [.tuningEnabledChanged(true)])
        #expect(TuningSnapshot.make(state: state, deadZone: 0.25).isTuned(.headForward))
    }

    @Test func withoutASkeletonNothingIsStored() {
        var calibration = Self.calibration
        calibration.skeleton = nil
        var state = state(calibration)
        reduce(&state, script)
        #expect(state.tuning == nil)
        #expect(state.lastTuningResult == .refused(.noSkeleton))
        reduce(&state, [.tuningResultCleared])
        #expect(state.lastTuningResult == nil)
    }

    @Test func recalibratingClearsTuning() {
        var state = state()
        reduce(&state, script)
        reduce(&state, [.calibrationCompleted(.camera(Self.calibration))])
        #expect(state.tuning == nil)
    }
}

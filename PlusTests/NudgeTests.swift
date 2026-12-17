import Foundation
import Testing

@testable import DorsoCore

@Suite("Nudge before blur")
struct NudgeTests {
    private let bad = PostureReading(timestamp: Date(), isBadPosture: true, severity: 0.8, issue: .headDropped)
    private let good = PostureReading.good

    /// Feeds `count` readings 0.1 s apart starting at `start`.
    private func feed(
        _ reading: PostureReading, count: Int, from start: Date, state: PostureMonitoringState, config: PostureConfig
    ) -> PostureMonitoringState {
        var state = state
        for i in 0..<count {
            state =
                PostureEngine.processReading(
                    reading, state: state, config: config, currentTime: start.addingTimeInterval(Double(i) / 10)
                ).newState
        }
        return state
    }

    @Test func cardFirstThenBlurIfStillBad() {
        var config = PostureConfig()
        config.nudgeLead = 4
        let t0 = Date(timeIntervalSince1970: 1000)

        // 1 s of slouching: past the 8-frame threshold, inside the nudge.
        var state = feed(bad, count: 10, from: t0, state: PostureMonitoringState(), config: config)
        #expect(state.currentIssue == .headDropped)  // card shows
        #expect(state.isCurrentlySlouching == false)  // no blur yet
        #expect(state.postureWarningIntensity == 0)

        // Still slouching past the nudge lead: blur joins in.
        state = feed(bad, count: 45, from: t0.addingTimeInterval(1), state: state, config: config)
        #expect(state.isCurrentlySlouching)
        #expect(state.postureWarningIntensity > 0)
    }

    @Test func fixingPostureDuringTheNudgeAvoidsTheBlur() {
        var config = PostureConfig()
        config.nudgeLead = 4
        let t0 = Date(timeIntervalSince1970: 1000)
        var state = feed(bad, count: 10, from: t0, state: PostureMonitoringState(), config: config)
        state = feed(good, count: 1, from: t0.addingTimeInterval(1), state: state, config: config)
        #expect(state.currentIssue == nil)
        #expect(state.isCurrentlySlouching == false)
    }

    @Test func zeroLeadWarnsAtOnce() {
        let t0 = Date(timeIntervalSince1970: 1000)
        let state = feed(bad, count: 10, from: t0, state: PostureMonitoringState(), config: PostureConfig())
        #expect(state.isCurrentlySlouching)
        #expect(state.currentIssue == .headDropped)
    }
}
